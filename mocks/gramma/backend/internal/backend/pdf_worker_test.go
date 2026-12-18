package backend

import (
	"bytes"
	"os"
	"strings"
	"testing"
)

func TestExtractPDFText(t *testing.T) {
	input, err := os.Open("seed-assets/mailbox/seed-02-review")
	if err != nil {
		t.Fatal(err)
	}
	defer input.Close()

	var text bytes.Buffer
	if err := ExtractPDFText(t.Context(), input, &text); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(text.String(), "Every pointer action has a keyboard equivalent.") {
		t.Fatal("PDF text is missing an expected sentence")
	}
}
