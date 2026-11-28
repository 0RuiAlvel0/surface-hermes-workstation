# 20 — Hermes Agent

**Goal:** an agent that lives on the machine, survives reboot, and can be summoned with
one chord.
**Time:** 20 min.

## Preconditions

A model provider account (or local model) and network access. No secrets go in
`config.yaml` — keys live in `~/.hermes/.env`.

## Detect

```bash
command -v hermes && hermes --version
systemctl --user is-active hermes-gateway.service
```

## Do

1. **Install.**

```bash
curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
exec $SHELL -l          # re-source so ~/.local/bin is on PATH
hermes --version
```

2. **Configure the model.**

```bash
hermes setup            # interactive: provider, model, API key
hermes doctor           # should report a working provider
```

`hermes setup` writes the key to `~/.hermes/.env` and the non-secret settings to
`~/.hermes/config.yaml`. Do not hand-edit `config.yaml` later — use
`hermes config set KEY VALUE`; a stray indent breaks the running agent.

3. **Install the background service** (this is what lets you message the machine, and what
the tray in module 30 observes):

```bash
hermes gateway install
hermes gateway status
```

4. **Install the session-state plugin** that the tray reads. It writes
`~/.hermes/state/needs-attention.json` when the agent is waiting on you. On this machine
it lives in `~/.hermes/plugins/hermes-session-status`; copy it from your backup or write
the two hooks (`on_human_input_request`, `on_human_input_resolved`).

5. **Place the repo's own scripts and units** (safe to re-run):

```bash
./install.sh --module 20
```

## Verify

```bash
./verify/20-hermes.sh
```

Expect `hermes on PATH`, a version string, the service active, `config.yaml present`.

## Rollback

```bash
hermes gateway uninstall
```

## Notes

- **Why a service and not just the TUI?** The TUI dies with your terminal; the background
  service keeps running so a message from your phone reaches the same agent that has the
  machine's tools. The tray in module 30 is a *view* of that process, not a second agent.
- Keep the working directory predictable: the agent inherits whatever directory it was
  started in. The Guake hook starts it in `$HOME`.
- `~/.hermes/.env` should be mode 600. The agent reads it; nothing else needs to.
- Profiles live under `~/.hermes/profiles/<name>/` and are independent. If you run more
  than one, the commands above take `--profile`.
