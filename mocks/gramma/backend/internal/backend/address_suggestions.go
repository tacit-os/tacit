package backend

import (
	"context"
	"strings"
)

// The address projection is maintained in the same transactions as message_list.
const addressInsert = `INSERT INTO message_addresses(message_id,account_id,date,address_key,email,name) `
const addressProjection = `SELECT DISTINCT m.id, m.account_id, m.date,
			lower(json_extract(address.value,'$.email')), json_extract(address.value,'$.email'),
			coalesce(json_extract(address.value,'$.name'),'')
		FROM message_list AS m,
			json_each(json_array(json_array(json_extract(m.summary,'$.from')),
				json_extract(m.summary,'$.to'), json_extract(m.summary,'$.cc'))) AS headers,
			json_each(headers.value) AS address
		WHERE m.mailbox NOT IN ('Drafts','Spam','Trash') AND json_extract(address.value,'$.email') LIKE '%@%'`

const addressSchema = `
	CREATE TABLE message_addresses (
		message_id TEXT NOT NULL REFERENCES message_list(id) ON DELETE CASCADE,
		account_id TEXT NOT NULL, date INTEGER NOT NULL,
		address_key TEXT NOT NULL, email TEXT NOT NULL, name TEXT NOT NULL
	);
	CREATE INDEX message_addresses_message ON message_addresses(message_id);
	CREATE INDEX message_addresses_account ON message_addresses(account_id,address_key,email,name,date);
	CREATE TRIGGER message_addresses_insert AFTER INSERT ON message_list BEGIN
		` + addressInsert + addressProjection + ` AND m.id=NEW.id;
	END;`

// SuggestAddresses ranks distinct correspondents from the address projection.
func (s *Store) SuggestAddresses(ctx context.Context, account, query string) ([]Address, error) {
	addresses := []Address{}
	query = strings.ToLower(strings.TrimSpace(query))
	if account == "" || len([]rune(query)) < 2 || len(query) > 254 {
		return addresses, nil
	}
	rows, err := s.db.QueryContext(ctx, `
		WITH matches AS (
			SELECT address_key AS key, email, name, MAX(date) AS date
			FROM message_addresses
			WHERE account_id=?1 AND `+visibleMailAccount+`
			  AND (instr(address_key,?2)>0 OR instr(lower(name),?2)>0)
			  AND address_key NOT IN (SELECT lower(email) FROM accounts)
			GROUP BY address_key,email,name
		), ranked AS (
			SELECT *, row_number() OVER (
				PARTITION BY key ORDER BY (name <> '') DESC, date DESC, name, email) AS occurrence
			FROM matches
		)
		SELECT name, email FROM ranked WHERE occurrence=1
		ORDER BY (instr(key, ?2)=1 OR instr(lower(name), ?2)=1) DESC, date DESC, key LIMIT 8
	`, account, query)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var address Address
		if err := rows.Scan(&address.Name, &address.Email); err != nil {
			return nil, err
		}
		addresses = append(addresses, address)
	}
	return addresses, rows.Err()
}
