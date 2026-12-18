package api

import (
	"testing"
	"time"
)

// A client that stops reading, as a sleeping computer does, never holds up the import, and still learns
// everything that says where the import stands once it reads again.
func TestProgressStreamNeverWaitsForTheClient(t *testing.T) {
	stream := newProgressStream()
	reading := make(chan struct{})
	var events []map[string]int
	sent := make(chan bool, 1)
	go func() {
		sent <- stream.send(func(value any) bool {
			<-reading
			events = append(events, value.(map[string]int))
			return true
		})
	}()

	added := make(chan struct{})
	go func() {
		for done := 0; done <= 5000; done++ {
			stream.add(done, 5000)
			if done == 2000 {
				stream.add(-2, 0)
			}
		}
		stream.close()
		close(added)
	}()
	select {
	case <-added:
	case <-time.After(5 * time.Second):
		t.Fatal("the import waited for a client that was not reading")
	}
	close(reading)
	if !<-sent {
		t.Fatal("the stream did not finish")
	}

	ready := -1
	for i, event := range events {
		if event["downloaded"] == -2 {
			ready = i
		}
		if i > 0 && event["downloaded"] >= 0 && events[i-1]["downloaded"] > event["downloaded"] {
			t.Fatalf("counts went backwards: %v", events)
		}
	}
	if ready < 0 {
		t.Fatalf("the past year being in was lost: %v", events)
	}
	if last := events[len(events)-1]; last["downloaded"] != 5000 {
		t.Fatalf("last count = %v, want 5000", last)
	}
	if len(events) > 10 {
		t.Fatalf("%d events waited for the client; counts it had not read should give way to newer ones", len(events))
	}
}

func TestProgressStreamStopsWhenTheClientHasGone(t *testing.T) {
	stream := newProgressStream()
	stream.add(1, 2)
	stream.close()
	if stream.send(func(any) bool { return false }) {
		t.Fatal("a failed write should end the stream")
	}
}
