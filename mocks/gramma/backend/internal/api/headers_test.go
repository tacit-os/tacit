package api

import (
	"net/http"
	"testing"
)

func TestHeadersRoute(t *testing.T) {
	h, _ := apiTest(t)
	page := decode[struct {
		Messages []struct {
			ID string `json:"id"`
		} `json:"messages"`
	}](t, request(t, h, "GET", "/v1/messages?account_id=work&mailbox=Inbox&limit=1", nil, http.StatusOK))
	if len(page.Messages) != 1 {
		t.Fatal("no seeded mail")
	}
	got := decode[struct {
		Headers []struct{ Name, Value string } `json:"headers"`
	}](t, request(t, h, "GET", "/v1/messages/"+page.Messages[0].ID+"/headers", nil, http.StatusOK))
	if len(got.Headers) == 0 || got.Headers[0].Name != "From" {
		t.Fatalf("headers = %+v", got.Headers)
	}
	request(t, h, "GET", "/v1/messages/missing/headers", nil, http.StatusNotFound)
}
