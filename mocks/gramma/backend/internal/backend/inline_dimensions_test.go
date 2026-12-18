package backend

import (
	"bytes"
	"image"
	"image/png"
	"testing"
)

func TestInlineDimensionsCoverPicturesPlacedInText(t *testing.T) {
	s, _, _ := openTest(t)
	var picture bytes.Buffer
	if err := png.Encode(&picture, image.NewRGBA(image.Rect(0, 0, 40, 20))); err != nil {
		t.Fatal(err)
	}
	d, err := s.SaveDraft(ctx, Message{AccountID: "work", BodyText: "Form:\n\nMileage", Attachments: []Attachment{
		{Filename: "placed.png", MediaType: "image/png", Data: picture.Bytes(), TextOffset: 5},
		{Filename: "attached.png", MediaType: "image/png", Data: picture.Bytes()}}})
	if err != nil {
		t.Fatal(err)
	}
	s.InlineDimensions(ctx, &d)
	if placed, attached := d.Attachments[0], d.Attachments[1]; placed.Width != 40 || placed.Height != 20 || attached.Width != 0 {
		t.Fatalf("dimensions: %+v", d.Attachments)
	}
}
