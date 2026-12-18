package api

import "sync"

// progressStream carries a sync's progress to a client that may stop reading for a while, for instance while its
// computer sleeps. The sync never waits for the client: counts the client has not read yet give way to newer ones,
// and the events that say where the import stands (the negative ones) are all kept, in order.
type progressStream struct {
	mu      sync.Mutex
	pending []map[string]int
	closed  bool
	wake    chan struct{}
}

func newProgressStream() *progressStream {
	return &progressStream{wake: make(chan struct{}, 1)}
}

func (p *progressStream) add(done, total int) {
	event := map[string]int{"downloaded": done, "total": total}
	p.mu.Lock()
	if n := len(p.pending); done >= 0 && n > 0 && p.pending[n-1]["downloaded"] >= 0 {
		p.pending[n-1] = event
	} else {
		p.pending = append(p.pending, event)
	}
	p.mu.Unlock()
	p.signal()
}

// close says no more events follow; send returns once it has written the ones still pending.
func (p *progressStream) close() {
	p.mu.Lock()
	p.closed = true
	p.mu.Unlock()
	p.signal()
}

func (p *progressStream) signal() {
	select {
	case p.wake <- struct{}{}:
	default:
	}
}

// send writes the events as they come, and reports false as soon as a write fails.
func (p *progressStream) send(write func(any) bool) bool {
	for {
		p.mu.Lock()
		events, closed := p.pending, p.closed
		p.pending = nil
		p.mu.Unlock()
		for _, event := range events {
			if !write(event) {
				return false
			}
		}
		if closed {
			return true
		}
		<-p.wake
	}
}
