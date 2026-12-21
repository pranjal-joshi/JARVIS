#!/usr/bin/env bash
# Environment and stack health check for this Mac. Read-only: changes nothing.
cd "$(dirname "$0")/../.."

ok()   { printf '  \033[36m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; problems=$((problems + 1)); }
problems=0

env_get() {
  [[ -f .env ]] || return 0
  awk -v key="$1" '
    BEGIN { prefix = key "=" }
    index($0, prefix) == 1 { print substr($0, length(prefix) + 1); exit }
  ' .env
}

echo "System"
if [[ "$(uname -s)" == "Darwin" ]]; then
  ok "macOS $(sw_vers -productVersion 2>/dev/null || echo '?') ($(uname -m))"
else
  bad "not macOS (uname -s = $(uname -s)); this setup targets macOS"
fi

echo "Prerequisites"
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  ok "Docker Desktop reachable ($(docker info --format '{{.ServerVersion}}, {{.Architecture}}' 2>/dev/null))"
else
  bad "Docker Desktop not reachable: start Docker Desktop and wait for the whale to settle"
fi

py=$(command -v python3 || true)
if [[ -n "$py" ]] && "$py" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 9) else 1)' 2>/dev/null; then
  ok "python3 $("$py" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null) ($py)"
elif [[ -n "$py" ]]; then
  bad "python3 is $("$py" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null); Python 3.9+ is needed for the host bridges"
else
  bad "python3 not found"
fi

pwsh_bin=$(env_get PWSH_PATH)
if [[ -z "$pwsh_bin" ]]; then
  pwsh_bin=$(command -v pwsh || true)
fi
if [[ -z "$pwsh_bin" && -x "$HOME/.local/bin/pwsh" ]]; then
  pwsh_bin="$HOME/.local/bin/pwsh"
fi
if [[ -n "$pwsh_bin" && -x "$pwsh_bin" ]]; then
  ok "PowerShell $("$pwsh_bin" -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()' 2>/dev/null | tr -d '\r') ($pwsh_bin)"
else
  warn "pwsh not found: powershell_read/run and watchers are off (see bridge/README.md)"
fi

adb_bin=$(env_get ADB_PATH)
adb_bin=${adb_bin:-adb}
if command -v "$adb_bin" >/dev/null 2>&1; then
  ok "adb found ($(command -v "$adb_bin"))"
else
  warn "adb not found (needed for phone tools): brew install android-platform-tools, or set ADB_PATH"
fi

echo "Environment"
if [[ -f .env ]]; then
  ok ".env present"
  missing=""
  for key in HUB_TOKEN_WEB HUB_TOKEN_SATELLITE HUB_TOKEN_PHONE DEVICE_BRIDGE_TOKEN EXPERT_BRIDGE_TOKEN; do
    value=$(env_get "$key")
    if [[ -z "$value" || "$value" == "change-me" ]]; then
      missing="$missing $key"
    fi
  done
  if [[ -n "$missing" ]]; then
    warn "missing or placeholder tokens:$missing (run scripts/mac/bootstrap.sh --ensure-tokens)"
  else
    ok "tokens generated"
  fi
else
  bad "no .env: run scripts/mac/bootstrap.sh"
fi

echo "Ollama"
llm_url=$(env_get LLM_BASE_URL)
llm_url=${llm_url:-http://host.docker.internal:11434/v1}
if [[ "$llm_url" == *"://ollama:"* || "$llm_url" == *"://ollama/"* ]]; then
  if docker info >/dev/null 2>&1 && docker compose ps --status running --services 2>/dev/null | grep -qx ollama; then
    ok "container Ollama running ($llm_url)"
  else
    bad "LLM_BASE_URL points at container Ollama ($llm_url) but the service is not running (use compose.ollama.yaml or host Ollama)"
  fi
elif [[ "$llm_url" == *"host.docker.internal:11434"* || "$llm_url" == *"127.0.0.1:11434"* || "$llm_url" == *"localhost:11434"* ]]; then
  ollama_url="http://127.0.0.1:${OLLAMA_PORT:-11434}"
  tags=$(curl -fsS --max-time 3 "$ollama_url/api/tags" 2>/dev/null || true)
  if [[ -n "$tags" ]]; then
    ok "host Ollama answering on $ollama_url (Metal on Apple Silicon)"
    if docker info >/dev/null 2>&1 && docker compose ps --status running --services 2>/dev/null | grep -qx ollama; then
      warn "bundled Ollama container is also running; stop it (docker compose stop ollama) when using host Ollama"
    fi
    if [[ -n "$py" ]]; then
      for key in LLM_MODEL EMBED_MODEL; do
        model=$(env_get "$key")
        [[ -z "$model" ]] && { [[ "$key" == "LLM_MODEL" ]] && model=qwen3.5:4b || model=nomic-embed-text; }
        [[ "$model" == claude-* ]] && continue
        if printf '%s' "$tags" | "$py" -c '
import json, sys
want = sys.argv[1]
models = {m.get("name", "") for m in json.load(sys.stdin).get("models", [])}
sys.exit(0 if (want in models or (":" not in want and want + ":latest" in models)) else 1)
' "$model"; then
          ok "model present: $model"
        else
          bad "model missing in Ollama: $model (run scripts/mac/pull-models.sh or ollama pull $model)"
        fi
      done
    fi
  else
    bad "host Ollama not answering on $ollama_url: open the Ollama app or run 'ollama serve'"
  fi
else
  warn "LLM_BASE_URL points to $llm_url (not a local Ollama; not checked)"
fi

echo "Host bridges"
check_bridge() {
  local label=$1 url=$2 token=$3 command=$4
  if [[ -z "$token" || "$token" == "change-me" ]]; then
    warn "$label token not set; $label is off"
  elif curl -fsS --max-time 3 -H "Authorization: Bearer $token" "${url%/}/health" >/dev/null 2>&1; then
    ok "$label is up ($url)"
  else
    bad "$label not answering at $url; start with: $command"
  fi
}
check_bridge "device bridge" "http://127.0.0.1:${DEVICE_BRIDGE_PORT:-8791}" "$(env_get DEVICE_BRIDGE_TOKEN)" "python3 bridge/device_bridge.py"
check_bridge "expert bridge" "http://127.0.0.1:${EXPERT_BRIDGE_PORT:-8790}" "$(env_get EXPERT_BRIDGE_TOKEN)" "python3 -I bridge/expert_bridge.py"

echo "Docker services"
if docker info >/dev/null 2>&1; then
  docker compose ps --format '  {{.Service}}: {{.Status}}' 2>/dev/null || warn "docker compose ps unavailable"
  docker network inspect ha_network >/dev/null 2>&1 && ok "ha_network exists (compose.ha.yaml can join it)" \
    || warn "ha_network missing (only needed for compose.ha.yaml)"
fi

echo "Hub"
if curl -fsS --max-time 3 http://127.0.0.1:8700/health >/dev/null 2>&1; then
  ok "hub health endpoint is up"
  web_token=$(env_get HUB_TOKEN_WEB)
  if [[ -n "$web_token" && "$web_token" != "change-me" ]]; then
    status=$(curl -fsS --max-time 5 -H "Authorization: Bearer $web_token" http://127.0.0.1:8700/v1/status 2>/dev/null || true)
    if [[ -n "$status" ]]; then
      ok "hub /v1/status accepts HUB_TOKEN_WEB"
      if [[ -n "$py" ]]; then
        printf '%s' "$status" | "$py" -c 'import json,sys; d=json.load(sys.stdin); l=d.get("llm") or {}; print("  model: %s | llm up: %s | voice: %s" % (l.get("model","?"), l.get("up","?"), d.get("voice",{}).get("engine","?")))' 2>/dev/null || true
      fi
    else
      bad "hub /v1/status rejected HUB_TOKEN_WEB or did not answer"
    fi
  else
    warn "HUB_TOKEN_WEB not set; cannot check /v1/status"
  fi
else
  bad "hub not healthy at http://localhost:8700 (run docker compose up -d --build)"
fi

echo "LAN proxy (phone HUD)"
if [[ -f .certs/lan.key && -f .certs/lan.crt ]]; then
  ok "LAN certificate present (.certs/lan.crt)"
else
  warn "no LAN certificate: run scripts/dev/make-cert.sh"
fi
if command -v lsof >/dev/null 2>&1 && lsof -nP -iTCP:3443 -sTCP:LISTEN >/dev/null 2>&1; then
  ok "LAN proxy listening on 3443"
else
  warn "LAN proxy not running (optional; for phone HUD: LAN_ALLOW='<phone IP>' UI_PORT=3000 node scripts/dev/lan-https.mjs)"
fi

echo "macOS permissions (for the terminal or launchd agent running the bridge)"
warn "verify once in System Settings > Privacy & Security: Screen Recording (screenshots), Automation for System Events/Spotify/Music, Files & Folders (Documents/Desktop/Downloads), and Notifications for Script Editor (osascript notifications)"
warn "lock_laptop needs no permission; enable 'require password after sleep' so display sleep locks the Mac"

echo
if [[ $problems -eq 0 ]]; then
  echo "All essential checks passed."
else
  echo "$problems essential check(s) need attention."
  exit 1
fi
