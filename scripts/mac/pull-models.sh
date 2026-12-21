#!/usr/bin/env bash
# Pull the embedding model and every local LLM named in .env (LLM_MODEL, LLM_MODELS) into Ollama.
# A name with a matching ollama/<name>.Modelfile is built from it (its FROM model is pulled
# first). Claude models (claude-*) run on the Anthropic API and are skipped.
# Default: host Ollama (macOS Metal). For the optional bundled container Ollama:
#   OLLAMA_BACKEND=container scripts/mac/pull-models.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; source .env; set +a

backend="${OLLAMA_BACKEND:-host}"

find_ollama() {
  if command -v ollama >/dev/null 2>&1; then
    command -v ollama
  elif [[ -x /Applications/Ollama.app/Contents/Resources/ollama ]]; then
    echo /Applications/Ollama.app/Contents/Resources/ollama
  elif [[ -x /usr/local/bin/ollama ]]; then
    echo /usr/local/bin/ollama
  else
    return 1
  fi
}

if [[ "$backend" == "host" ]]; then
  if ! ollama_bin=$(find_ollama); then
    echo "Ollama CLI not found. Start the Ollama app or install it (https://ollama.com/download/mac)," >&2
    echo "or use the bundled CPU fallback: COMPOSE_FILE=compose.yaml:compose.ollama.yaml and OLLAMA_BACKEND=container." >&2
    exit 1
  fi
  pull() { "$ollama_bin" pull "$1"; }
  create_from_file() {
    local model=$1 file=$2 base
    base=$(sed -n 's/^FROM //p' "$file")
    pull "$base"
    "$ollama_bin" create "$model" -f "$file"
  }
elif [[ "$backend" == "container" ]]; then
  compose_ollama() { docker compose -f compose.yaml -f compose.ollama.yaml "$@"; }
  pull() { compose_ollama exec -T ollama ollama pull "$1"; }
  create_from_file() {
    local model=$1 file=$2 base
    base=$(sed -n 's/^FROM //p' "$file")
    pull "$base"
    compose_ollama exec -T ollama sh -c "cat > /tmp/Modelfile && ollama create '$model' -f /tmp/Modelfile" < "$file"
  }
else
  echo "OLLAMA_BACKEND must be 'host' or 'container' (got '$backend')." >&2
  exit 2
fi

models=("${EMBED_MODEL:-nomic-embed-text}" "${LLM_MODEL:-qwen3.5:4b}")
if [[ -n "${LLM_MODELS:-}" ]]; then
  IFS=, read -ra extra <<< "$LLM_MODELS"
  models+=("${extra[@]}")
fi

for model in "${models[@]}"; do
  model="${model// /}"
  [[ -z "$model" || "$model" == claude-* ]] && continue
  file="ollama/${model}.Modelfile"
  if [[ -f "$file" ]]; then
    echo "building $model from $file"
    create_from_file "$model" "$file"
  else
    echo "pulling $model"
    pull "$model"
  fi
done
if [[ "$backend" == "host" ]]; then
  "$ollama_bin" list
else
  compose_ollama exec -T ollama ollama list
fi
