# JARVIS: local-first home assistant (POC)

A local-first, voice + web AI assistant with tool access to the home (Home Assistant via MCP),
an Obsidian vault (plain markdown) as long-term memory, and a holographic HUD. Everything runs in Docker;
nothing is exposed to the internet.

```
             ┌──────────── HA Assist (voice satellites) ────────────┐
             │  STT: whisper (Wyoming)   TTS: piper / tts-jarvis    │
             └───────────────┬──────────────────────────────────────┘
                             │ OpenAI-compatible /v1/chat/completions (token = source "satellite")
 browser HUD ──► ui (Next.js) ──► hub (FastAPI) ──► Ollama (qwen3.5:4b on host Metal, nomic-embed-text)
   mic/TTS        server proxy     │  agent loop ─► tool registry ─► MCP: Home Assistant
                                   │  approval gate (web/phone approve, never voice)
                                   │  audit log (SQLite)
                                   └► Obsidian vault (markdown) ◄─► Qdrant index
```

## Status

| Phase | What | State |
|---|---|---|
| 1 | Repo, compose, env, scripts | done |
| 2 | Hub agent + Ollama + HA MCP + approvals + audit | done and tested; HA link needs your setup ([docs/ha-setup.md](docs/ha-setup.md)) |
| 3 | Obsidian vault: search, jarvis/ memory, journal, Qdrant sync, daily summary, tasks | done (sample graph) |
| 4 | Wyoming STT/TTS, hub as HA agent, VoiceStudio cloned voice | hub side done; HA pipeline is your setup; cloned voice needs your clip |
| 5 | HUD v1: orb, chat, action timeline, approval cards, memory panel | done |
| 6–10 | Shell/filesystem/homelab MCP, audio, ESPHome, 3D graph, phone, Proxmox | not started |

See [docs/STATUS.md](docs/STATUS.md) for the detailed done/todo list.

## Quick start (macOS + Docker Desktop)

Prerequisites: Docker Desktop, [Ollama for macOS](https://ollama.com/download/mac) (the app or CLI, running on the host so it uses Metal), and Python 3.9+ (the stock macOS `python3` is enough for the bridges).

```bash
scripts/mac/bootstrap.sh          # creates .env with fresh tokens (never overwrites)
docker compose up -d --build      # files + profiles come from COMPOSE_FILE / COMPOSE_PROFILES in .env
scripts/mac/pull-models.sh        # LLM + embedding model into host Ollama (builds ollama/<name>.Modelfile names)
scripts/mac/doctor.sh             # checks macOS prerequisites, host Ollama, ports, services, hub status
# optional: keep the host bridges running at login
scripts/mac/launchd-bridges.sh install
```

Open http://localhost:3000. Type or press ◉ to talk (the browser asks for the mic).

| Service | Address | Notes |
|---|---|---|
| UI | http://localhost:3000 | loopback only |
| Hub | http://localhost:8700 | `/health`, `/v1/*` need a bearer token |
| Qdrant | http://localhost:6333 | loopback only |
| Ollama | http://localhost:11434 | host app on macOS (Metal); optional container fallback below |
| VoiceStudio | http://localhost:3900 | only with `--profile voicestudio` |
| Wyoming | whisper:10300, piper:10200, tts-jarvis:10210 | no host ports; HA reaches them via `compose.ha.yaml` |

## Compose files and profiles

| Command | Starts |
|---|---|
| `docker compose up -d` | hub, qdrant, ui (uses host Ollama via `host.docker.internal:11434`) |
| `-f compose.yaml -f compose.ollama.yaml` | + bundled Ollama CPU fallback (set `LLM_BASE_URL`/`EMBED_BASE_URL` to `http://ollama:11434/v1`) |
| `--profile voice` | + whisper, piper |
| `--profile voicestudio` | + VoiceStudio and its Wyoming bridge (cloned voice) |
| `-f compose.yaml -f compose.ha.yaml` | joins the existing `ha_network` so HA can reach hub + Wyoming |

### Models

The default is `qwen3.5:4b` + `nomic-embed-text` in host Ollama. `scripts/mac/pull-models.sh` pulls
the models named in `.env`; a model with an `ollama/<name>.Modelfile` is created from that file.
Switch models with `LLM_MODEL` (and extras in `LLM_MODELS`) or the HUD model picker. The NVIDIA
overlays (`compose.gpu*.yaml`) are optional Linux-only files and do not apply to macOS Docker Desktop.

**Wit dial.** JARVIS's humour has three levels: 0 plain, 1 dry (the default), 2 playful. Say "be more serious",
"dial the humour up", "wit to zero for an hour" or "no jokes in here" (that room's satellite only); it runs by
code, without the model, and never asks. `JARVIS_WIT` sets the starting level, `JARVIS_ADDRESS` the "sir", and
`GET/POST/DELETE /v1/wit` reads and sets it from the HUD. Small models are dependable at 0; 2 is best effort.

## Expert uplink (optional)

For hard questions JARVIS can consult Claude Code or opencode on this machine (`ask_expert`).
Run `python3 -I bridge/expert_bridge.py` on the host; each question needs your
approval in the HUD and the expert runs answer-only, with no tools. See [bridge/README.md](bridge/README.md).

Device tools (Mac laptop + Android over ADB) use the device bridge: `python3 bridge/device_bridge.py`.
Both bridges run with the stock macOS Python 3.9+ and no extra packages; macOS asks for Automation,
Screen Recording, Files & Folders and notification permissions on first use. See the permission table
in [bridge/README.md](bridge/README.md). To start them at login with launchd, run
`scripts/mac/launchd-bridges.sh install`.

## Security model

- **Source by token.** Each client has its own bearer token (`HUB_TOKEN_SATELLITE/WEB/PHONE`). The token,
  not the request body, decides the source; replies and events go only to that source.
- **Allow-listed tools.** MCP tools are hidden unless matched in [mcp/servers.yaml](mcp/servers.yaml),
  each tagged `read`, `write` or `destructive`. Server annotations can raise risk, never lower it.
- **Approval gate.** What asks is set in [policy/policy.yaml](policy/policy.yaml): by default `destructive`
  and `external` tools wait for Approve/Deny in the HUD (or phone) and `write` tools run, audited. Making or
  changing a skill always asks. The satellite token can never approve; a satellite asks on your phone and
  announces the result when you decide. Unapproved calls time out and are not run.
- **Agent memory scope.** The agent writes only to `jarvis/*` pages and the journal unless a tool for your
  pages is called (`add_to_page`, the edit tools); those are `write` (allowed by the default policy) or
  `destructive` (deletes, which ask).
- **Untrusted content.** Tool results and KB text are fenced and labelled as data. Text from outside (web
  pages, messages, files, Home Assistant's data, and your own notes outside `jarvis/`) is tracked through the
  turn: once a turn has read any, a `write` or `destructive` change asks first when its arguments hold words
  or numbers you didn't say ("all lights" after you asked what a page says). "Turn off the study lamp" after a
  look at the house still just runs. The sample graph's injection page ([[Untrusted Clipping]]) is the test.
- **Exposure.** Every host port binds to 127.0.0.1. Remote access is meant to go through Tailscale (later phase).
- **Audit.** Every tool call (including denied/timed-out ones) is in the SQLite audit log (`/v1/audit`).
- **Files and PowerShell on the Mac** (device bridge, PowerShell 7 for macOS). `read_file`/`list_files` only read: folders listed in
  `DEVICE_FILES_ALLOW`, or `*` for your home folder; credential-looking files (`.env`, keys, `.ssh`, password
  stores) stay unreadable. `powershell_read` runs look-only commands (or a named check such as `disk_space`)
  without asking; `powershell_run` asks every time. [bridge/ps_classify.ps1](bridge/ps_classify.ps1) checks each
  command with PowerShell's parser and refuses file writes, moves and deletes (cmdlets and `rm`/`cp`/`mv`),
  nested shells, `osascript` and `iex`. The output
  of both counts as outside text (taint).
- **Webhooks.** `POST /v1/hooks/<name>` with the webhook secret starts `trigger: webhook` skills (Home Assistant,
  GitHub, Azure DevOps, IFTTT, scripts). Managed in the HUD under ⚙ → webhooks; see [docs/SKILLS.md](docs/SKILLS.md).
- **Watchers and notifications.** A watcher is a look-only command (gh, az, macOS tools, any PowerShell) the bridge
  runs on a schedule; new items notify you (macOS notification, phone, HUD, voice) and fire `trigger: watch` skills.
  They live in `config/watchers.json` (not in git), changed only from the HUD's **watch** panel: the model has no
  tool for it, commands the PowerShell check blocks are refused, and one that isn't proven look-only needs your
  "I trust it". "Draft with Claude" there sends your description to Claude (only when you press it); you test and
  save. The first run only learns what exists. Item text is outside text: skills see it fenced and tainted.
  `send_notification` lets chat and skills notify you (only you, so no approval).
- **Restarts.** Timers (`timers.json`), approvals, grants and skill schedules (`skills.json`) are kept on disk.
  A timer that came due while the hub was down rings at start-up, marked late; a daily skill missed by under 6 h runs late.

## Layout

```
hub/        FastAPI agent service (Python 3.13, uv)       hub/tests: ~205 tests
ui/         Next.js 16 HUD (PWA)
kb/         sample Obsidian vault (markdown)
mcp/        servers.yaml allow-lists
voice/      VoiceStudio profile notes, reference clip folder (git-ignored)
esphome/    satellite YAML (Phase 7)
audio/      Music Assistant + Sendspin (Phase 7)
scripts/    mac/ host scripts and dev/LAN helpers
docs/       HA setup, status, decisions, test guides
```

## Development

```bash
cd hub && uv sync && uv run pytest        # hub tests (no Docker needed)
# without uv:
python3.13 -m venv .venv && .venv/bin/pip install -e . pytest && .venv/bin/pytest -q
cd ui && npm ci && npm run dev            # HUD against a hub on :8700 (set HUB_TOKEN_WEB)
```
