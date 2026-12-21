#!/usr/bin/env bash
# First-run setup. Safe to re-run: never overwrites .env values or an existing graph.
#  - seeds data/kb-graph (git-ignored) from kb/sample-graph
#  - creates .env from .env.example with fresh random tokens
#  - scripts/mac/bootstrap.sh --ensure-tokens fills missing/change-me tokens in an existing .env
set -euo pipefail
cd "$(dirname "$0")/../.."

TOKEN_KEYS="HUB_TOKEN_SATELLITE HUB_TOKEN_WEB HUB_TOKEN_PHONE VOICESTUDIO_API_KEY DEVICE_BRIDGE_TOKEN EXPERT_BRIDGE_TOKEN"

usage() {
  echo "Usage: scripts/mac/bootstrap.sh [--ensure-tokens]" >&2
  exit 2
}

ensure_arg=0
case "${1:-}" in
  "") ;;
  --ensure-tokens) ensure_arg=1 ;;
  *) usage ;;
esac
if [[ $# -gt 1 ]]; then usage; fi

new_token() {
  openssl rand -base64 32 | LC_ALL=C tr -d '/+=\n'
}

env_value() {
  local file=$1 key=$2
  awk -v key="$key" '
    BEGIN { prefix = key "=" }
    index($0, prefix) == 1 { print substr($0, length(prefix) + 1); exit }
  ' "$file"
}

set_env_value() {
  local file=$1 key=$2 value=$3 tmp
  tmp=$(mktemp "${file}.XXXXXX")
  awk -v key="$key" -v val="$value" '
    BEGIN { prefix = key "="; found = 0 }
    index($0, prefix) == 1 { print prefix val; found = 1; next }
    { print }
    END { if (!found) print prefix val }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

missing_tokens() {
  local key value missing=""
  for key in $TOKEN_KEYS; do
    value=$(env_value .env "$key")
    if [[ -z "$value" || "$value" == "change-me" ]]; then
      missing="$missing $key"
    fi
  done
  printf '%s' "${missing# }"
}

if [[ ! -d data/kb-graph ]]; then
  mkdir -p data && cp -r kb/sample-graph data/kb-graph
  echo "Seeded data/kb-graph from kb/sample-graph (point KB_GRAPH_PATH at your own Obsidian vault later)."
fi

if [[ -f .env ]]; then
  if [[ $ensure_arg -eq 0 ]]; then
    missing=$(missing_tokens)
    echo ".env already exists; leaving it alone."
    if [[ -n "$missing" ]]; then
      echo "Missing or placeholder tokens: $missing"
      echo "Run scripts/mac/bootstrap.sh --ensure-tokens to generate only the missing ones."
    fi
    exit 0
  fi
  changed=""
  for key in $TOKEN_KEYS; do
    value=$(env_value .env "$key")
    if [[ -z "$value" || "$value" == "change-me" ]]; then
      set_env_value .env "$key" "$(new_token)"
      changed="$changed $key"
    fi
  done
  chmod 600 .env
  if [[ -n "$changed" ]]; then
    echo "Filled missing tokens in .env:${changed}"
  else
    echo ".env already has all tokens; nothing changed."
  fi
  exit 0
fi

cp .env.example .env
chmod 600 .env
for key in $TOKEN_KEYS; do
  set_env_value .env "$key" "$(new_token)"
done
echo "Created .env with fresh tokens. Add HA_TOKEN when you set up Home Assistant (docs/ha-setup.md)."
