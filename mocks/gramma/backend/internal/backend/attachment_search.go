package backend

import (
	"archive/zip"
	"bytes"
	"context"
	"database/sql"
	"encoding/xml"
	"errors"
	"io"
	"mime"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"golang.org/x/text/encoding/unicode"
	"golang.org/x/text/transform"
)

const maxIndexedAttachmentText = 1 << 20
const maxIndexedDocumentSize = 32 << 20

const messageSearchMatch = ` AND id IN (
	SELECT message_id FROM search WHERE search MATCH ?
	UNION
	SELECT file.message_id FROM attachment_search
	JOIN message_search_attachments AS file ON file.attachment_id=attachment_search.attachment_id
	WHERE attachment_search MATCH ?
)`

const attachmentSearchSchema = `
		CREATE VIRTUAL TABLE attachment_search USING fts5(
			attachment_id UNINDEXED, indexed_revision UNINDEXED, content, tokenize='unicode61 remove_diacritics 2');
		CREATE TABLE attachment_search_pending (
			attachment_id TEXT PRIMARY KEY REFERENCES attachments(id) ON DELETE CASCADE);
		CREATE TABLE attachment_search_generation (id INTEGER PRIMARY KEY, value INTEGER NOT NULL);
		CREATE TABLE message_search_attachments (
			message_id TEXT REFERENCES messages(id) ON DELETE CASCADE,
			attachment_id TEXT NOT NULL, PRIMARY KEY (message_id,attachment_id));
		CREATE INDEX message_search_attachment_id ON message_search_attachments(attachment_id);
		INSERT INTO attachment_search_generation VALUES(1,0);
		CREATE TRIGGER attachment_search_enqueue AFTER INSERT ON attachments BEGIN
			INSERT INTO attachment_search_pending VALUES(NEW.id);
		END;
		CREATE TRIGGER message_search_attachments_insert AFTER INSERT ON messages BEGIN
			INSERT OR IGNORE INTO message_search_attachments
			SELECT NEW.id, json_extract(value,'$.id') FROM json_each(NEW.payload,'$.attachments')
			WHERE json_extract(value,'$.id') IS NOT NULL;
		END;
		CREATE TRIGGER message_search_attachments_update AFTER UPDATE OF payload ON messages
		WHEN json_extract(OLD.payload,'$.attachments') IS NOT json_extract(NEW.payload,'$.attachments') BEGIN
			DELETE FROM message_search_attachments WHERE message_id=NEW.id;
			INSERT OR IGNORE INTO message_search_attachments
			SELECT NEW.id, json_extract(value,'$.id') FROM json_each(NEW.payload,'$.attachments')
			WHERE json_extract(value,'$.id') IS NOT NULL;
		END;
		CREATE TRIGGER attachment_search_delete AFTER DELETE ON attachments BEGIN
			DELETE FROM attachment_search WHERE rowid=OLD.rowid;
		END;`

func (s *Store) runAttachmentSearch(ctx context.Context, pdfWorker string) {
	defer close(s.attachmentSearchDone)
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			// Give startup queries a chance to finish before indexing cached files.
			for ctx.Err() == nil {
				worked, err := s.indexNextAttachment(ctx, pdfWorker)
				if err != nil || !worked {
					break
				}
			}
		}
	}
}

func (s *Store) indexNextAttachment(ctx context.Context, pdfWorker string) (bool, error) {
	var rowID int64
	var id, filename, mediaType, digest string
	err := s.db.QueryRowContext(ctx, `
		SELECT attachments.rowid,id,filename,media_type,digest
		FROM attachment_search_pending AS pending
		JOIN attachments ON id=pending.attachment_id
		WHERE ? OR (lower(media_type) NOT LIKE 'application/pdf%'
		            AND lower(filename) NOT LIKE '%.pdf')
		ORDER BY pending.rowid LIMIT 1`, pdfWorker != "").Scan(&rowID, &id, &filename, &mediaType, &digest)
	if errors.Is(err, sql.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}

	text := extractAttachmentText(ctx, pdfWorker, filepath.Join(s.path+".blobs", digest), filename, mediaType)
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return false, err
	}
	defer tx.Rollback()
	done, err := tx.ExecContext(ctx, `
		DELETE FROM attachment_search_pending
		WHERE attachment_id=(SELECT id FROM attachments WHERE rowid=? AND id=? AND digest=?)`, rowID, id, digest)
	if err != nil {
		return false, err
	}
	added, err := done.RowsAffected()
	if err != nil {
		return false, err
	}
	if added > 0 && text != "" {
		var revision int64
		if err := tx.QueryRowContext(ctx, "UPDATE attachment_search_generation SET value=value+1 WHERE id=1 RETURNING value").Scan(&revision); err != nil {
			return false, err
		}
		if _, err := tx.ExecContext(ctx, `
			INSERT INTO attachment_search(rowid,attachment_id,indexed_revision,content) VALUES(?,?,?,?)`,
			rowID, id, revision, text); err != nil {
			return false, err
		}
	}
	return true, tx.Commit()
}

func extractAttachmentText(ctx context.Context, pdfWorker, path, filename, mediaType string) string {
	kind, _, _ := mime.ParseMediaType(mediaType)
	ext := strings.ToLower(filepath.Ext(filename))
	switch {
	case kind == "application/pdf" || ext == ".pdf":
		if pdfWorker == "" {
			return ""
		}
		file, err := os.Open(path)
		if err != nil {
			return ""
		}
		defer file.Close()
		info, err := file.Stat()
		if err != nil || !info.Mode().IsRegular() || info.Size() > maxIndexedDocumentSize {
			return ""
		}
		ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, pdfWorker, PDFWorkerCommand)
		cmd.Stdin = file
		cmd.Env = []string{"GOMEMLIMIT=128MiB"}
		out, err := cmd.StdoutPipe()
		if err != nil || cmd.Start() != nil {
			return ""
		}
		text := readAttachmentText(out)
		_, readErr := io.Copy(io.Discard, out)
		if err := cmd.Wait(); err != nil || readErr != nil {
			return ""
		}
		return text
	case ext == ".docx" || kind == "application/vnd.openxmlformats-officedocument.wordprocessingml.document":
		return readDocumentXML(path, "word/document.xml")
	case ext == ".odt" || kind == "application/vnd.oasis.opendocument.text":
		return readDocumentXML(path, "content.xml")
	case strings.HasPrefix(kind, "text/") || ext == ".txt" || ext == ".md" || ext == ".csv" || ext == ".log":
		file, err := os.Open(path)
		if err != nil {
			return ""
		}
		defer file.Close()
		return readAttachmentText(transform.NewReader(file, unicode.BOMOverride(unicode.UTF8.NewDecoder())))
	}
	return ""
}

func readAttachmentText(reader io.Reader) string {
	content, err := io.ReadAll(io.LimitReader(reader, maxIndexedAttachmentText))
	if err != nil || bytes.IndexByte(content, 0) >= 0 {
		return ""
	}
	return strings.TrimSpace(strings.ToValidUTF8(string(content), " "))
}

func readDocumentXML(path, entry string) string {
	info, err := os.Stat(path)
	if err != nil || info.Size() > maxIndexedDocumentSize {
		return ""
	}
	doc, err := zip.OpenReader(path)
	if err != nil {
		return ""
	}
	defer doc.Close()
	for _, file := range doc.File {
		if file.Name != entry {
			continue
		}
		stream, err := file.Open()
		if err != nil {
			return ""
		}
		defer stream.Close()
		decoder := xml.NewDecoder(io.LimitReader(stream, maxIndexedAttachmentText))
		var text strings.Builder
		for {
			token, err := decoder.Token()
			if err != nil {
				break
			}
			if value, ok := token.(xml.CharData); ok {
				text.Write(value)
				text.WriteByte(' ')
			}
		}
		return strings.TrimSpace(text.String())
	}
	return ""
}
