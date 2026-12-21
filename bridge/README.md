# Expert bridge (Claude Code / opencode)

Lets JARVIS hand a hard question to a stronger model through the coding CLIs installed on this
machine. The local 2b model calls the `ask_expert` tool; the hub posts the question to this bridge;
the bridge runs the CLI and returns the answer, which JARVIS shows as its reply.

```
HUD ──► hub (Docker) ──ask_expert──► [approval card: EXTERNAL] ──► bridge (host, 127.0.0.1:8790)
                                                                     ├─ claude -p   (your Claude plan)
                                                                     └─ opencode run (free models)
```

## Run it

From the repo root, in a terminal that stays open:

```bash
python3 -I bridge/expert_bridge.py
```

It needs `EXPERT_BRIDGE_TOKEN` in `.env` (bootstrap or a random string) and listens on
`127.0.0.1:8790` only; containers reach it as `host.docker.internal`. Ctrl+C stops it. With the
bridge stopped, `ask_expert` just reports that it isn't reachable.

| Setting (`.env`) | Default | |
|---|---|---|
| `EXPERT_BRIDGE_TOKEN` | — | empty = tool not registered in the hub |
| `EXPERT_DEFAULT_ENGINE` | `claude` | or `opencode`; JARVIS can also pick per question |
| `EXPERT_CLAUDE_MODEL` | CLI default | e.g. `sonnet`, `opus` |
| `EXPERT_OPENCODE_MODEL` | `opencode/big-pickle` | `opencode models` lists them (`*-free` are free) |
| `EXPERT_TIMEOUT_S` | `150` | per call |

## Safety

- **Every call needs your approval** in the HUD (risk `external`, violet card "LEAVES THIS MACHINE").
  The card shows the exact question and context that will be sent. The voice satellite can't approve.
- **Answer-only.** Claude Code runs with `--tools ""`, `--strict-mcp-config`, no session persistence;
  opencode with `--pure` and a sandbox `opencode.json` that switches all tools and permissions off.
  Both run in an empty temp folder, so the expert can't read files or run commands.
- Bearer token, loopback only, one call at a time, size limits; logs hold metadata, never the text.
- What you send goes to Anthropic (Claude Code) or to the opencode provider. Free opencode models
  may log or train on prompts: don't approve anything private for them.
- On this work laptop don't point opencode at the `github-copilot/*` models (work licence).

## Limits

- Free opencode models have a usage quota; when it's used up the bridge returns
  "Free usage limit reached" quickly instead of hanging.
- Claude Code calls count against your Claude plan limits.

# Device bridge (this Mac + Android over ADB)

`device_bridge.py` gives the hub the `mac_*`, `ps_*`, `fs_*` and `adb_*` tools. Same pattern as the expert
bridge: host-only (127.0.0.1:8791), bearer token, standard library only (Python 3.9+).

```
python3 bridge/device_bridge.py
```

Needs: `adb` (`brew install android-platform-tools`) and PowerShell 7 for watchers and `powershell_read/run`
(the osx-arm64 tarball unpacked anywhere, e.g. `~/.local/bin/pwsh`; no sudo).

Settings in `.env`: `DEVICE_BRIDGE_TOKEN`, `ADB_PATH`, `DEVICE_ADB_ALLOW` (hardware serials JARVIS may touch),
`DEVICE_MAC_APPS` (`name=App` apps it may open), `DEVICE_FILES_ALLOW` (folders it may read), `PWSH_PATH`.

### macOS permissions (asked once, for the app that started the bridge: Terminal, iTerm, Claude...)

| Feature | Permission |
|---|---|
| `laptop_screenshot` | Screen Recording |
| active app in `laptop_status`, Spotify/Music control | Automation (System Events, Spotify, Music) |
| `send_notification` to the Mac | Notifications for Script Editor (osascript posts as it) |
| reading Documents, Desktop, Downloads | Files and Folders |
| `lock_laptop` | none; locks via display sleep when "require password after sleep" is on |

## Pair a phone over Wi-Fi (Android 11+)

The phone and laptop must be on the same LAN. ADB runs on the laptop; the hub only talks to the bridge.

1. Phone: Settings → About phone → tap *Build number* 7 times (developer options).
2. Phone: Developer options → **Wireless debugging** → on → **Pair device with pairing code**.
   It shows `IP:PORT` and a 6-digit code (this pairing port is different from the connect port).
3. Laptop: `adb pair 192.168.0.42:37123` and type the code. Pairing is remembered.
4. Laptop: `adb connect 192.168.0.42:41567` with the `IP:PORT` shown on the main Wireless debugging screen.
5. Ask JARVIS "list android devices" (or `adb devices -l` plus `adb -s <id> shell getprop ro.serialno`),
   copy the device's **serial** into `DEVICE_ADB_ALLOW` in `.env`, restart the bridge.

The connect port changes when wireless debugging restarts: re-run step 4 or ask JARVIS to
"reconnect the phone at IP:PORT" (`adb_connect`). The allow-list uses the hardware serial, so it survives that.

## Risk levels

| Tools | Risk | Approval |
|---|---|---|
| `mac_info`, `mac_screenshot`, `fs_list`, `fs_read`, `ps_read`, `adb_devices`, `adb_info`, `adb_screenshot` | read | no |
| `mac_media`, `mac_open`, `mac_lock`, `mac_notify`, `adb_open_app`, `adb_key`, `adb_connect` | write | no (audited) |
| `ps_run` | destructive | yes, each time |
| `adb_tap`, `adb_type`, `adb_shell`, `adb_install`, `adb_uninstall` | destructive | yes, each time |

No shell passthrough on the Mac; apps open only from `DEVICE_MAC_APPS`; APKs install only from `data/apk/`.
`ps_classify.ps1` refuses commands that write, move or delete files (Remove-Item, rm, cp, mv, find -delete...),
nested shells and interpreters (bash, zsh, python, osascript), `security` (the keychain) and downloads.
Screenshots land in `data/screenshots/` (git-ignored).

## Pair with a QR code (easier, several phones)

HUD header → **devices** → **pair a phone (QR)**. On the phone: Developer options → Wireless debugging →
**Pair device with QR code**, scan. The bridge finds the phone over mDNS (`adb mdns services`), pairs
with the one-time code, and adb connects to it. Then press **allow** so JARVIS may use it (kept in
`data/adb-allow.json`, alongside `DEVICE_ADB_ALLOW`). Repeat for each phone; all stay connected at
once, and every `adb_*` tool takes a `device` (model or serial) when more than one is allowed.
Pairing and allowing are HUD-only: the model has no tool for them.

## Messages, calls and notifications

No app on the phone and no root: the bridge uses `adb shell` (content providers for SMS, call log
and contacts; `dumpsys notification` for notifications; intents plus a UI dump to press **Send**).

| Tool | What | Approval |
|---|---|---|
| `adb_notifications` | recent notifications, any app (WhatsApp, Messages, Gmail...), filter by app | no |
| `adb_sms_read`, `adb_call_log`, `adb_contacts` | inbox, recent calls, a contact's number | no |
| `adb_call_answer`, `adb_call_end` | answer / hang up | no |
| `adb_sms_send`, `adb_whatsapp_send`, `adb_call` | send / call a number or contact name | yes, each time |

Sending needs the phone unlocked (the bridge refuses when it sees the lock screen) and the screen
on; it opens the chat with the text filled in and presses Send. If it can't find Send (an unusual
SMS app, a WhatsApp update), it says so and leaves the message ready on the phone. A contact name
must match exactly one number, otherwise you get the matches to choose from.

Some phones (Xiaomi/MIUI, some Samsung builds) block `content query` for SMS or the call log from
adb; those tools then return the phone's error. Notifications still work there.

# Keep the bridges running at login (macOS launchd)

The bridges can be started automatically at login by per-user launchd agents, with `PATH` set for
Homebrew, `~/.local/bin` (claude, pwsh), `~/.opencode/bin` and `~/.bun/bin`:

```bash
scripts/mac/launchd-bridges.sh install     # write ~/Library/LaunchAgents plists and start them
scripts/mac/launchd-bridges.sh status      # launchd state and PIDs
scripts/mac/launchd-bridges.sh logs        # tail ~/Library/Logs/JARVIS/*.log
scripts/mac/launchd-bridges.sh restart     # after changing .env or bridge code
scripts/mac/launchd-bridges.sh uninstall   # stop and remove the plists (logs stay)
```

`install` always starts the device bridge (it needs `DEVICE_BRIDGE_TOKEN`) and starts the expert
bridge only when `EXPERT_BRIDGE_TOKEN` is set. `start`, `stop` and `restart` operate on the plists
that exist. Logs go to `~/Library/Logs/JARVIS/com.jarvis.*.log`. A bridge started by launchd uses
the Python found by `scripts/mac/launchd-bridges.sh`; set `JARVIS_PYTHON=/path/to/python3` to override.

macOS privacy permissions are granted per app that starts the bridge. If launchd starts it, the
permission prompt appears for `python3` or the bridge's terminal app; after granting a permission,
restart the agent with `scripts/mac/launchd-bridges.sh restart`. If a permission is missing, the
bridge returns a message naming the pane to open in System Settings > Privacy & Security.
