package backend

import (
	"context"
	"io"
	"os"

	gofastcore "github.com/AOShei/go-fast-core"
	gofastpdf "github.com/AOShei/go-fast-pdf"
)

const PDFWorkerCommand = "extract-pdf"

// ExtractPDFText runs in the worker process. The caller passes an open PDF on stdin.
func ExtractPDFText(ctx context.Context, input *os.File, output io.Writer) error {
	info, err := input.Stat()
	if err != nil {
		return err
	}
	if !info.Mode().IsRegular() || info.Size() > maxIndexedDocumentSize {
		return ErrInvalid
	}
	doc, err := gofastpdf.Extract(ctx, input, info.Size(), &gofastcore.Options{
		Workers: 1,
		Images:  gofastcore.ImagesNone,
		Limits: gofastcore.Limits{
			MaxInputBytes:   maxIndexedDocumentSize,
			MaxDecodedBytes: 64 << 20,
			MaxTextBytes:    maxIndexedAttachmentText,
			MaxParts:        100,
		},
	})
	if err != nil {
		return err
	}
	return doc.WriteText(output, &gofastcore.RenderOptions{Furniture: true})
}
