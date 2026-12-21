import json
from enum import StrEnum
from functools import lru_cache

from pydantic import SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict


class Source(StrEnum):
    """Where a request came from. Replies route only back to this source."""

    SATELLITE = "satellite"
    WEB = "web"
    PHONE = "phone"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    hub_token_satellite: SecretStr | None = None
    hub_token_web: SecretStr | None = None
    hub_token_phone: SecretStr | None = None
    # inbound webhooks (POST /v1/hooks/<name>): set here, or make one in the HUD's webhooks panel; empty = off
    hub_webhook_secret: SecretStr = SecretStr("")
    hub_db_path: str = "jarvis.db"
    # every conversation turn as the model saw it, in traces.db next to the hub's database (0 = not kept)
    trace_days: float = 30
    # dreaming (kb/dreaming.py): each night the last days' notes and what the user said become jarvis/dreams,
    # whose short version rides in every conversation
    dream_enabled: bool = True
    dream_at: str = "03:00"  # local time
    dream_days: int = 3  # how far back a dream looks (it carries on from the last one)
    dream_context: bool = True  # put what is kept on jarvis/dreams into the system prompt
    dream_model: str = ""  # the model a dream asks, one of LLM_CHOICES ("" = the chat model of the moment)
    hub_log_level: str = "info"
    # Browser origins allowed to call the hub directly (the UI proxies, so usually none).
    hub_cors_origins: str = ""

    # "echo" runs without an LLM (tests, smoke checks); "tools" is the real agent.
    agent: str = "tools"
    llm_base_url: str = "http://host.docker.internal:11434/v1"
    llm_api_key: SecretStr = SecretStr("ollama")
    llm_model: str = "qwen3.5:4b"
    # models the HUD may switch between at runtime (comma list); llm_model is always included
    llm_models: str = ""
    llm_timeout_s: float = 180
    # JSON merged into every chat request, e.g. {"reasoning_effort": "none"}
    llm_extra_body: str = "{}"
    # per-model overrides of llm_extra_body, JSON {"model": {...}} (e.g. thinking on for one model)
    llm_model_extra: str = "{}"
    # models on other OpenAI-compatible servers (vLLM, llama.cpp, LM Studio...), shown in the model picker
    # beside the local ones: JSON {"name": {"base_url": "http://host:port/v1", "model": "id on that server",
    # "key_env": "ENV_VAR_WITH_ITS_KEY"}}. "model" defaults to the name; "key_env" may be left out.
    llm_endpoints: str = "{}"
    # where requests go when the selected model is rate limited (HTTP 429): the picker switches to it and
    # the HUD shows an alert; empty = no fallback (the user is told to try again)
    llm_fallback_model: str = ""
    # a bigger model (a picker name: e.g. the fine-tuned LFM3 on the DGX) a turn is sent to when the selected
    # small model goes in circles, or when tool selection is unsure (best match below LLM_ESCALATE_BELOW, 0 = only
    # on failure). Only that turn: the picker stays where it is. Empty = never.
    llm_escalate_model: str = ""
    llm_escalate_below: float = 0.0
    # a model on another server (LLM_ENDPOINTS) gets at most this much context per request: a cloud free tier
    # counts tokens per minute (Groq about 8,000), so a smaller request means fewer rate limits; 0 = no cap
    llm_remote_context_tokens: int = 4000
    approval_timeout_s: float = 90
    # Claude models (ids starting "claude-") go to the Anthropic API instead of llm_base_url.
    # Empty key = Claude models are hidden from the model picker and never used.
    anthropic_api_key: SecretStr = SecretStr("")
    claude_effort: str = "low"  # low keeps spoken replies quick; medium/high think longer
    # risk levels that wait for approval (comma list of read, write, external, destructive);
    # everything else runs straight away and is audited
    approval_risks: str = "destructive,external"
    # tools the model never sees or may call (internal names, comma list): free-form control of the phone
    model_hidden_tools: str = "adb_tap,adb_type,adb_shell,adb_install,adb_uninstall,adb_connect"
    # local models get only this many request-relevant tools (plus a few always-on ones); 0 = all tools.
    # Claude models always get every visible tool.
    tool_select_k: int = 4  # plus the core tools and the best one's family: 6-9 offered
    # the local model's context window (OLLAMA_CONTEXT_LENGTH): conversations are trimmed to fit; 0 = off
    llm_context_tokens: int = 8192
    # notes scoring below this are not returned by search_notes (nomic cosine)
    kb_min_score: float = 0.6
    # where the user lives, for "weather at home"; empty = the first place on the jarvis/location page
    home_place: str = ""
    # requests like "what time is it" or "set a timer" answered by code without the model
    fast_paths: bool = True
    # JARVIS's humour: 0 plain, 1 dry (the usual), 2 playful. Changed by voice ("be more serious") or the HUD;
    # this is the level it starts from and goes back to (persona/wit.py)
    jarvis_wit: int = 1
    # how JARVIS addresses the user: "sir", "ma'am", a name, or empty for none
    jarvis_address: str = "sir"

    mcp_config: str = "../mcp/servers.yaml"
    # what may run without a human: rules, budgets, grants (guard/policy.py). Missing = APPROVAL_RISKS only.
    policy_file: str = "../policy/policy.yaml"

    kb_graph_dir: str = "../kb/sample-graph"
    kb_graph_name: str = ""  # defaults to the folder name
    kb_sync_interval_s: int = 300
    qdrant_url: str = "http://qdrant:6333"
    embed_base_url: str = "http://host.docker.internal:11434/v1"
    embed_model: str = "nomic-embed-text"

    whisper_uri: str = "tcp://whisper:10300"
    piper_uri: str = "tcp://piper:10200"
    stt_language: str = "en"
    tts_engine: str = "auto"
    voicestudio_url: str = "http://voicestudio:3900/v1"
    voicestudio_api_key: SecretStr = SecretStr("")
    voicestudio_tts_model: str = "tts-1"
    voicestudio_voice: str = "jarvis"

    # expert bridge (bridge/expert_bridge.py on the host): empty token = ask_claude/ask_opencode tool off
    expert_bridge_url: str = "http://host.docker.internal:8790"
    expert_bridge_token: SecretStr = SecretStr("")
    expert_default_engine: str = "claude"
    expert_timeout_s: float = 170
    # device bridge (bridge/device_bridge.py on the host): empty token = device tools off
    device_bridge_url: str = "http://host.docker.internal:8791"
    device_bridge_token: SecretStr = SecretStr("")
    # web search (Exa, exa.ai): empty key = web_search tool off
    exa_api_key: SecretStr = SecretStr("")
    web_search_approval: bool = True  # the query leaves this machine: ask each time unless set false

    # voice satellites
    voice_followup_s: float = 120  # a satellite's last turns are kept this long for follow-ups
    # approval risks a satellite user may give by saying "yes" (the rest wait for the HUD or phone)
    voice_confirm_risks: str = "external"
    # an approval a satellite asks for (the HUD or phone decides): the turn ends at once ("I've asked on your
    # phone") and the action runs, and is announced, when approved within this many seconds. 0 = the satellite
    # request waits for the decision (up to APPROVAL_TIMEOUT_S), which Home Assistant may time out on
    voice_async_approval_s: float = 600
    # what satellites announce unasked: timer, skill, call (background answers are always announced)
    voice_announce: str = "timer,skill,call"
    # Home Assistant REST (optional): HA_URL defaults to HA_MCP_URL without /api/mcp
    ha_url: str = ""
    ha_mcp_url: str = ""
    ha_token: SecretStr = SecretStr("")
    ha_notify_service: str = ""  # e.g. mobile_app_pixel_9a: approval requests pushed to the phone
    ha_announce_entity: str = ""  # e.g. assist_satellite.home_voice: announcements spoken there
    hud_url: str = ""  # opened by the approval notification, e.g. https://192.168.1.20:3443

    def token_sources(self) -> dict[str, Source]:
        """Map each configured bearer token to the source it may speak for.
        Empty or placeholder tokens are treated as disabled."""
        pairs = {
            Source.SATELLITE: self.hub_token_satellite,
            Source.WEB: self.hub_token_web,
            Source.PHONE: self.hub_token_phone,
        }
        return {
            tok.get_secret_value(): src
            for src, tok in pairs.items()
            if tok and tok.get_secret_value() not in ("", "change-me")
        }

    def ask_for(self) -> frozenset:
        from jarvis_hub.approval.gate import Risk
        return frozenset(Risk(r.strip()) for r in self.approval_risks.split(",") if r.strip())

    def hidden_tools(self) -> frozenset[str]:
        from jarvis_hub.tools.names import internal_name
        return frozenset(internal_name(t.strip()) for t in self.model_hidden_tools.split(",") if t.strip())

    def voice_confirm(self) -> frozenset:
        from jarvis_hub.approval.gate import Risk
        return frozenset(Risk(r.strip()) for r in self.voice_confirm_risks.split(",") if r.strip())

    def ha_base_url(self) -> str:
        url = self.ha_url or self.ha_mcp_url.removesuffix("/").removesuffix("/api/mcp")
        return url.rstrip("/")

    def llm_extra(self) -> dict:
        return json.loads(self.llm_extra_body or "{}")

    def llm_per_model(self) -> dict:
        return json.loads(self.llm_model_extra or "{}")

    def llm_endpoints_map(self) -> dict:
        try:
            data = json.loads(self.llm_endpoints or "{}")
        except ValueError:
            return {}
        return {k: v for k, v in data.items() if isinstance(v, dict) and v.get("base_url")}

    def claude_ready(self) -> bool:
        return bool(self.anthropic_api_key.get_secret_value())

    def llm_choices(self) -> list[str]:
        extra = [m.strip() for m in self.llm_models.split(",") if m.strip()]
        models = list(dict.fromkeys([self.llm_model, *extra, *self.llm_endpoints_map()]))
        return [m for m in models if not m.startswith("claude-") or self.claude_ready()]

    def default_llm(self) -> str:
        """LLM_MODEL, or the first local choice when it names Claude but no API key is set."""
        choices = self.llm_choices()
        return self.llm_model if self.llm_model in choices else (choices[0] if choices else self.llm_model)


@lru_cache
def get_settings() -> Settings:
    return Settings()
