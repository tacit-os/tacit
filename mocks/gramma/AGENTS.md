# Working on gràmma

Follow the [repository rules](../../AGENTS.md) and [contributing guide](../../CONTRIBUTING.md). Use [ARCHITECTURE.md](ARCHITECTURE.md) to find the relevant code.

- Share UI behavior across providers and hosts. Keep protocol details in adapters, host details in entry points, and UI differences tied to account capabilities. Use Tacit Kit and theme roles.
- Guard asynchronous results against scope and selection changes. Preserve cached mail and pending work across retries and restarts.
- Use synthetic fixtures and isolated profiles for tests. Keep private mail and credentials out of fixtures and logs.

Run the relevant checks from this directory:

```sh
(cd backend && go test ./... && go vet ./...)
(cd backend/quotedbody && go test ./...)
node --test frontend/tests/*.test.cjs
python3 tests/test_grammad_integration.py
sh tests/run_qml_frontend.sh
sh tests/run_grammad_frontend.sh
```

See the [frontend guide](frontend/FRONTEND.md) for the Qt build and [go.mod](backend/go.mod) for the Go version.
