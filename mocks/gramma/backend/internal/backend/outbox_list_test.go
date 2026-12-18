package backend

import "testing"

// The Outbox shows each message that has not gone with what it says and to whom; one that may or may not have gone
// can be taken back to Drafts like one that failed.
func TestOutboxShowsWaitingMailAndTakesUncertainMailBack(t *testing.T) {
	s, p, svc := openTest(t)
	p.FailNext(ctx, "work")
	failedDraft := draft(t, s, "Failed")
	failed, err := svc.SendDraft(ctx, failedDraft.ID, "outbox-failed")
	if err != nil {
		t.Fatal(err)
	}
	svc.Flush(ctx)
	unsure := draft(t, s, "Unsure")
	uncertain, err := svc.SendDraft(ctx, unsure.ID, "outbox-unsure")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.Claim(ctx); err != nil {
		t.Fatal(err)
	}
	if err := s.Recover(ctx); err != nil {
		t.Fatal(err)
	}

	jobs, err := s.ActiveJobs(ctx)
	if err != nil || len(jobs) != 2 {
		t.Fatalf("outbox: %+v, %v", jobs, err)
	}
	for i, want := range []struct{ id, state, subject string }{
		{failed.ID, "failed", "Failed"}, {uncertain.ID, "uncertain", "Unsure"},
	} {
		job := jobs[i]
		if job.ID != want.id || job.State != want.state || job.Outgoing == nil || job.Outgoing.Subject != want.subject ||
			job.Outgoing.AccountID != "work" || len(job.Outgoing.To) == 0 {
			t.Fatalf("job %d: %+v %+v", i, job, job.Outgoing)
		}
	}
	single, err := s.Job(ctx, uncertain.ID)
	if err != nil || single.Outgoing == nil || single.Outgoing.Subject != "Unsure" {
		t.Fatalf("single job: %+v, %v", single, err)
	}

	if err := s.UndoSend(ctx, uncertain.ID); err != nil {
		t.Fatal(err)
	}
	restored, err := s.Get(ctx, unsure.ID)
	if err != nil || restored.Mailbox != "Drafts" {
		t.Fatalf("restored draft: %+v, %v", restored, err)
	}
	if jobs, err := s.ActiveJobs(ctx); err != nil || len(jobs) != 1 || jobs[0].ID != failed.ID {
		t.Fatalf("outbox after taking one back: %+v, %v", jobs, err)
	}
}
