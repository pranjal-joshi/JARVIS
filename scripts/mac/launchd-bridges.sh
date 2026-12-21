#!/usr/bin/env bash
# Keep the host bridges running with per-user launchd agents on macOS.
#   scripts/mac/launchd-bridges.sh install     write plists and start available bridges at login
#   scripts/mac/launchd-bridges.sh start       start installed bridges
#   scripts/mac/launchd-bridges.sh stop        stop and unload them
#   scripts/mac/launchd-bridges.sh restart     restart them
#   scripts/mac/launchd-bridges.sh status      show launchd state and PIDs
#   scripts/mac/launchd-bridges.sh logs        tail bridge logs (Ctrl+C stops tailing)
#   scripts/mac/launchd-bridges.sh uninstall   stop and remove the plists
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
AGENTS="$HOME/Library/LaunchAgents"
LOGS="$HOME/Library/Logs/JARVIS"
DOMAIN="gui/$(id -u)"
DEVICE_LABEL="com.jarvis.device-bridge"
EXPERT_LABEL="com.jarvis.expert-bridge"
DEVICE_PLIST="$AGENTS/$DEVICE_LABEL.plist"
EXPERT_PLIST="$AGENTS/$EXPERT_LABEL.plist"

usage() {
  echo "Usage: scripts/mac/launchd-bridges.sh {install|uninstall|start|stop|restart|status|logs}" >&2
  exit 2
}

env_get() {
  [[ -f "$ROOT/.env" ]] || return 0
  awk -v key="$1" '
    BEGIN { prefix = key "=" }
    index($0, prefix) == 1 { print substr($0, length(prefix) + 1); exit }
  ' "$ROOT/.env"
}

find_python() {
  if [[ -n "${JARVIS_PYTHON:-}" && -x "$JARVIS_PYTHON" ]]; then
    echo "$JARVIS_PYTHON"
    return
  fi
  local candidate
  for candidate in "$(command -v python3 2>/dev/null || true)" /opt/homebrew/bin/python3 /usr/bin/python3; do
    if [[ -n "$candidate" && -x "$candidate" ]] && "$candidate" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 9) else 1)' 2>/dev/null; then
      echo "$candidate"
      return
    fi
  done
  return 1
}

xml_escape() {
  printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

write_plist() {
  local plist=$1 label=$2 script=$3 python=$4
  shift 4
  local path_env="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.local/bin:$HOME/.opencode/bin:$HOME/.bun/bin"
  local root_xml script_xml path_xml log_xml err_xml args_xml="" arg
  root_xml=$(xml_escape "$ROOT")
  script_xml=$(xml_escape "$script")
  path_xml=$(xml_escape "$path_env")
  log_xml=$(xml_escape "$LOGS/$label.log")
  err_xml=$(xml_escape "$LOGS/$label.err.log")
  for arg in "$@"; do
    args_xml="$args_xml    <string>$(xml_escape "$arg")</string>"$'\n'
  done
  cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>$(xml_escape "$python")</string>
${args_xml}    <string>$script_xml</string>
  </array>
  <key>WorkingDirectory</key>
  <string>$root_xml</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$path_xml</string>
    <key>HOME</key>
    <string>$(xml_escape "$HOME")</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>10</integer>
  <key>StandardOutPath</key>
  <string>$log_xml</string>
  <key>StandardErrorPath</key>
  <string>$err_xml</string>
</dict>
</plist>
EOF
}

is_loaded() {
  launchctl print "$DOMAIN/$1" >/dev/null 2>&1
}

bootout_label() {
  local label=$1
  if is_loaded "$label"; then
    launchctl bootout "$DOMAIN/$label" >/dev/null 2>&1 || true
  fi
}

load_plist() {
  local label=$1 plist=$2
  bootout_label "$label"
  launchctl bootstrap "$DOMAIN" "$plist"
  launchctl enable "$DOMAIN/$label" >/dev/null 2>&1 || true
}

bridge_labels() {
  [[ -f "$DEVICE_PLIST" ]] && echo "$DEVICE_LABEL"
  [[ -f "$EXPERT_PLIST" ]] && echo "$EXPERT_LABEL"
  return 0
}

plist_for() {
  if [[ "$1" == "$DEVICE_LABEL" ]]; then echo "$DEVICE_PLIST"; else echo "$EXPERT_PLIST"; fi
}

do_install() {
  local python
  if [[ ! -f "$ROOT/.env" ]]; then
    echo "No .env at $ROOT/.env. Run scripts/mac/bootstrap.sh first." >&2
    exit 1
  fi
  if ! python=$(find_python); then
    echo "Python 3.9+ not found. Install Python or set JARVIS_PYTHON=/path/to/python3." >&2
    exit 1
  fi
  local device_token expert_token installed=0
  device_token=$(env_get DEVICE_BRIDGE_TOKEN)
  if [[ -z "$device_token" || "$device_token" == "change-me" ]]; then
    echo "DEVICE_BRIDGE_TOKEN is missing in .env. Run scripts/mac/bootstrap.sh --ensure-tokens first." >&2
    exit 1
  fi
  mkdir -p "$AGENTS" "$LOGS"
  write_plist "$DEVICE_PLIST" "$DEVICE_LABEL" "$ROOT/bridge/device_bridge.py" "$python"
  load_plist "$DEVICE_LABEL" "$DEVICE_PLIST"
  installed=1
  echo "Installed and started $DEVICE_LABEL (logs: $LOGS/$DEVICE_LABEL.log)"
  expert_token=$(env_get EXPERT_BRIDGE_TOKEN)
  if [[ -n "$expert_token" && "$expert_token" != "change-me" ]]; then
    write_plist "$EXPERT_PLIST" "$EXPERT_LABEL" "$ROOT/bridge/expert_bridge.py" "$python" -I
    load_plist "$EXPERT_LABEL" "$EXPERT_PLIST"
    echo "Installed and started $EXPERT_LABEL (logs: $LOGS/$EXPERT_LABEL.log)"
  else
    echo "Skipping $EXPERT_LABEL: EXPERT_BRIDGE_TOKEN is empty (optional; fill it and re-run install)."
  fi
  if [[ $installed -eq 0 ]]; then
    echo "No bridge was installed." >&2
    exit 1
  fi
}

do_uninstall() {
  local label
  for label in "$DEVICE_LABEL" "$EXPERT_LABEL"; do
    bootout_label "$label"
    rm -f "$(plist_for "$label")"
  done
  echo "Removed JARVIS launchd agents (logs remain in $LOGS)."
}

do_start() {
  local label plist
  for label in $(bridge_labels); do
    plist=$(plist_for "$label")
    load_plist "$label" "$plist"
    echo "Started $label"
  done
}

do_stop() {
  local label
  for label in "$DEVICE_LABEL" "$EXPERT_LABEL"; do
    if is_loaded "$label"; then
      bootout_label "$label"
      echo "Stopped $label"
    fi
  done
}

do_restart() {
  local label plist
  for label in $(bridge_labels); do
    plist=$(plist_for "$label")
    if is_loaded "$label"; then
      launchctl kickstart -k "$DOMAIN/$label"
    else
      load_plist "$label" "$plist"
    fi
    echo "Restarted $label"
  done
}

do_status() {
  local label found=0
  for label in "$DEVICE_LABEL" "$EXPERT_LABEL"; do
    if is_loaded "$label"; then
      found=1
      echo "$label:"
      launchctl print "$DOMAIN/$label" 2>/dev/null | grep -E '^\s*(state|pid) =' || true
    elif [[ -f "$(plist_for "$label")" ]]; then
      echo "$label: installed but not loaded"
    else
      echo "$label: not installed"
    fi
  done
  return 0
}

command=${1:-}
case "$command" in
  install) do_install ;;
  uninstall) do_uninstall ;;
  start) do_start ;;
  stop) do_stop ;;
  restart) do_restart ;;
  status) do_status ;;
  logs)
    mkdir -p "$LOGS"
    tail -n 50 -f "$LOGS"/*.log 2>/dev/null || echo "No logs yet in $LOGS"
    ;;
  *) usage ;;
esac
