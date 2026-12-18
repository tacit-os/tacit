package backend

import "testing"

func TestSignatureTextKeepsLinesAndReadsEntities(t *testing.T) {
	for _, row := range []struct{ html, text string }{
		{"Lorenz<br>Moss Studio", "Lorenz\nMoss Studio"},
		{"<div dir=\"ltr\"><div>Lorenz</div><div><b>Moss</b> &amp; Studio</div></div>", "Lorenz\nMoss & Studio"},
		{"<p>Kind  regards,</p>\n<p>Lorenz</p>", "Kind regards,\nLorenz"},
		{"Lorenz<br><br><br><br>Studio", "Lorenz\n\nStudio"},
		{"", ""},
	} {
		if got := signatureText(row.html); got != row.text {
			t.Errorf("%q: got %q, want %q", row.html, got, row.text)
		}
	}
}
