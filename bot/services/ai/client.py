"""Minimal OpenAI-compatible chat client (AnyModel and similar gateways).

Configuration (environment, never committed):
  AI_BASE_URL         default https://anymodel.org/v1
  AI_API_KEY_USER     key for the user-facing navigator
  AI_API_KEY_ADMIN    key for admin tools (falls back to the user key)
  AI_MODEL_USER       default am/nemotron-3-ultra-550b-a55b
  AI_MODEL_ADMIN      default am/nemotron-3-ultra-550b-a55b
  AI_MODEL_FALLBACK   default am/nemotron-3.5-lightning-30b-a3b
  AI_REASONING_EFFORT optional (low|medium|high): sent as reasoning_effort to cut "thinking" time
  AI_RPM_USER / AI_RPM_ADMIN / AI_RPM_AGENT / AI_RPM_REVIEWER  requests per minute per key (default 30 / 20 / 12 / 10); a 429 pauses the key
  AI_API_KEY_AGENT + AI_MODEL_AGENT (comma list, best first): the autonomous agent; AI_MODEL_REVIEWER: second-opinion reviewer (uses AI_API_KEY_ADMIN)
"""
from __future__ import annotations

import asyncio
import logging
import os
import re
import time

import aiohttp

logger = logging.getLogger(__name__)


class AIError(Exception):
    pass


def _env(name: str, default: str = "") -> str:
    return os.getenv(name, default).strip()


def base_url() -> str:
    return (_env("AI_BASE_URL") or "https://anymodel.org/v1").rstrip("/")


def _raw_keys(role: str) -> str:
    user_key = _env("AI_API_KEY_USER")
    if role == "agent":  # the autonomous developer has its own key (and balance); never falls back to another role's key
        return _env("AI_API_KEY_AGENT") or user_key
    if role in {"admin", "reviewer"}:
        return _env("AI_API_KEY_ADMIN") or user_key
    return user_key


def keys_for(role: str) -> list[str]:
    """Every key of a role. A comma separated list rotates round-robin; a key that hit a limit sits out for a while."""
    return [k.strip() for k in _raw_keys(role).split(",") if k.strip()]


def key_for(role: str) -> str:
    keys = keys_for(role)
    return keys[0] if keys else ""


_key_paused: dict[str, float] = {}
_rotation: dict[str, int] = {}


def _pause_key(key: str, seconds: float) -> None:
    _key_paused[key] = time.monotonic() + max(1.0, min(seconds, 1800.0))


def pick_key(role: str, skip: set[str] | None = None) -> str:
    """Next usable key (round-robin). If all are paused, the one that wakes up first."""
    keys = [k for k in keys_for(role) if k not in (skip or set())]
    if not keys:
        return ""
    now = time.monotonic()
    start = _rotation.get(role, 0)
    _rotation[role] = start + 1
    for i in range(len(keys)):
        key = keys[(start + i) % len(keys)]
        if _key_paused.get(key, 0.0) <= now:
            return key
    return min(keys, key=lambda k: _key_paused.get(k, 0.0))


def agent_models() -> list[str]:
    """Ordered model chain for the autonomous agent: AI_MODEL_AGENT is a comma-separated list, best first."""
    raw = _env("AI_MODEL_AGENT") or "am/nemotron-3-ultra-550b-a55b,am/nemotron-3.5-lightning-30b-a3b"
    models = [m.strip() for m in raw.split(",") if m.strip()]
    return models or ["am/nemotron-3-ultra-550b-a55b"]


def model_for(role: str) -> str:
    if role == "agent":
        return agent_models()[0]
    if role == "reviewer":
        return _env("AI_MODEL_REVIEWER") or "am/nemotron-3.5-lightning-30b-a3b"
    if role == "admin":
        return _env("AI_MODEL_ADMIN") or "am/nemotron-3-ultra-550b-a55b"
    return _env("AI_MODEL_USER") or "am/nemotron-3-ultra-550b-a55b"


def group_model() -> str | None:
    """Optional faster model just for group chats (AI_MODEL_GROUP); None = the normal user model."""
    return _env("AI_MODEL_GROUP") or None


def fallback_model() -> str:
    """Empty string = no fallback (set AI_MODEL_FALLBACK to «-», «none» or «off»)."""
    value = _env("AI_MODEL_FALLBACK")
    if value.lower() in {"-", "none", "off", "no", "0"}:
        return ""
    return value or "am/nemotron-3.5-lightning-30b-a3b"


_SPAM = re.compile(
    r"(you must join our channel|join (?:our|the) channel to use|to use this bot, you must|subscribe to (?:our|the) channel to"
    r"|undress|ai porn|generai\.org|t\.me/\+?[A-Za-z0-9_]*(?:official|mudra|bot)\b|подпишись на (?:наш )?канал, чтобы)",
    re.I,
)


def looks_like_provider_spam(text: str) -> bool:
    """Adverts and subscription gates injected by free relays; they must never be posted as the bot's reply."""
    return bool(text) and bool(_SPAM.search(text))


def is_configured(role: str = "user") -> bool:
    return bool(key_for(role))


_DEFAULT_RPM = {"user": 600, "admin": 600, "agent": 600, "reviewer": 600}
_MAX_WAIT = 15.0
_calls: dict[str, list[float]] = {}
_paused_until: dict[str, float] = {}


def _rpm(role: str) -> int:
    try:
        return max(1, int(_env(f"AI_RPM_{role.upper()}") or _DEFAULT_RPM.get(role, 20)))
    except ValueError:
        return _DEFAULT_RPM.get(role, 20)


async def _acquire(role: str) -> None:
    """Sliding-window budget per key. Waits briefly for a free slot, otherwise fails fast so callers can fall back."""
    deadline = time.monotonic() + _MAX_WAIT
    while True:
        now = time.monotonic()
        window = [t for t in _calls.get(role, []) if now - t < 60.0]
        _calls[role] = window
        pause = _paused_until.get(role, 0.0) - now
        wait = max(pause, (window[0] + 60.0 - now) if len(window) >= _rpm(role) else 0.0)
        if wait <= 0:
            window.append(now)
            return
        if now + wait > deadline:
            raise AIError("AI rate limit: budget exhausted, try again shortly")
        await asyncio.sleep(min(wait, 1.0))


def clear_pause(role: str) -> None:
    """Lift the role-wide pause after a 429: a model whose daily allowance ended must not block its fallback."""
    _paused_until.pop(role, None)


def _pause(role: str, seconds: float) -> None:
    _paused_until[role] = time.monotonic() + max(1.0, min(seconds, 120.0))


async def _chat_key(
    messages: list[dict],
    *,
    key: str,
    role: str = "user",
    model: str | None = None,
    tools: list[dict] | None = None,
    max_tokens: int = 1200,
    temperature: float = 0.2,
    timeout: float = 45.0,
) -> dict:
    """Return the assistant message dict. Raises AIError on any failure."""
    await _acquire(role)
    payload: dict = {
        "model": model or model_for(role),
        "messages": messages,
        "max_tokens": max_tokens,
        "temperature": temperature,
        "stream": False,
    }
    effort = (_env("AI_REASONING_EFFORT") or "low").lower()
    if effort in {"low", "medium", "high"} and not _no_effort.get(payload["model"]):
        payload["reasoning_effort"] = effort
    if tools and not _no_tools.get(payload["model"]):
        payload["tools"] = tools
        payload["tool_choice"] = "auto"
    try:
        async with aiohttp.ClientSession(timeout=aiohttp.ClientTimeout(total=timeout)) as session:
            async with session.post(
                f"{base_url()}/chat/completions",
                json=payload,
                headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
            ) as response:
                body = await response.json(content_type=None)
                if response.status >= 400:
                    # Log status and provider error text only: never headers or keys.
                    detail = (body.get("error") if isinstance(body, dict) else None) or ""
                    if response.status == 429:
                        try:
                            retry_after = float(response.headers.get("Retry-After") or 20)
                        except ValueError:
                            retry_after = 20.0
                        _pause_key(key, retry_after)
                    elif response.status in {401, 402, 403}:
                        _pause_key(key, 900.0)
                    raise AIError(f"HTTP {response.status}: {str(detail)[:200]}")
    except AIError as exc:
        # A model that rejects reasoning_effort: remember it and retry once without the parameter.
        if "reasoning_effort" in payload and str(exc).startswith("HTTP 400") and "reason" in str(exc).lower():
            _no_effort[payload["model"]] = True
            return await chat(messages, role=role, model=payload["model"], tools=tools, max_tokens=max_tokens,
                              temperature=temperature, timeout=timeout)
        # A model without tool support: remember it and retry once as plain chat.
        if tools and payload.get("tools") and str(exc).startswith("HTTP 4") and not str(exc).startswith("HTTP 429") and "tool" in str(exc).lower():
            _no_tools[payload["model"]] = True
            return await chat(messages, role=role, model=payload["model"], tools=None, max_tokens=max_tokens,
                              temperature=temperature, timeout=timeout)
        raise
    except Exception as exc:  # network, timeout, bad JSON
        raise AIError(type(exc).__name__) from exc
    try:
        choice = body["choices"][0]
        message = choice["message"]
    except (KeyError, IndexError, TypeError) as exc:
        raise AIError("malformed response") from exc
    if looks_like_provider_spam(str(message.get("content") or "")):
        # The upstream relay answered with its own advert / "join our channel" gate instead of a completion.
        raise AIError("provider returned an advert instead of an answer")
    if not str(message.get("content") or "").strip() and not message.get("tool_calls"):
        # Reasoning models can spend the whole budget on thinking and return no text.
        if choice.get("finish_reason") == "length" and max_tokens < MAX_RETRY_TOKENS:
            # The model thought for the whole budget: retry once with a much bigger one instead of failing the user.
            return await chat(messages, role=role, model=payload["model"], tools=tools,
                              max_tokens=min(max_tokens * 4, MAX_RETRY_TOKENS), temperature=temperature, timeout=timeout)
        raise AIError("token budget used up by reasoning" if choice.get("finish_reason") == "length" else "empty answer")
    return message


async def chat(messages: list[dict], *, role: str = "user", **kwargs) -> dict:
    """Return the assistant message dict. Rotates through the role's keys: a key that is rate limited or rejected is skipped."""
    tried: set[str] = set()
    while True:
        key = pick_key(role, tried)
        if not key:
            raise AIError("AI is not configured" if not tried else "all AI keys are exhausted")
        try:
            return await _chat_key(messages, key=key, role=role, **kwargs)
        except AIError as exc:
            tried.add(key)
            retryable = str(exc).startswith(("HTTP 429", "HTTP 401", "HTTP 402", "HTTP 403"))
            if not retryable or len(tried) >= len(keys_for(role)):
                raise


MAX_RETRY_TOKENS = 4000
_no_effort: dict[str, bool] = {}
_no_tools: dict[str, bool] = {}
# Circuit breaker: when the primary model just timed out or errored, the next requests go straight to
# the fallback for a few minutes instead of making every user wait for the full timeout again.
PRIMARY_COOLDOWN = 180.0
PRIMARY_TIMEOUT = 12.0
_primary_down_until: dict[tuple[str, str], float] = {}


HEDGE_AFTER = 6.0  # seconds: a slow request is duplicated, the first answer wins (cuts the long tail)


async def _hedged(factory, delay: float = HEDGE_AFTER):
    first = asyncio.ensure_future(factory())
    done, _ = await asyncio.wait({first}, timeout=delay)
    if done:
        return first.result()
    pending = {first, asyncio.ensure_future(factory())}
    last: Exception | None = None
    try:
        while pending:
            done, pending = await asyncio.wait(pending, return_when=asyncio.FIRST_COMPLETED)
            for task in done:
                try:
                    return task.result()
                except AIError as exc:
                    last = exc
        raise last or AIError("no answer")
    finally:
        for task in pending:
            task.cancel()


_fallback_bad_until: dict[str, float] = {}
FALLBACK_COOLDOWN = 600.0


async def chat_with_fallback(messages: list[dict], *, role: str = "user", **kwargs) -> dict:
    """Primary model first with a short slice of the budget, then the fallback. If the fallback itself is broken
    (e.g. HTTP 404 model_not_found), the slow primary gets the full budget instead of the user getting an error."""
    primary_model = kwargs.get("model") or model_for(role)
    fallback = fallback_model()
    key = (role, primary_model)
    total = float(kwargs.get("timeout", 45.0))
    now = time.monotonic()
    fallback_ok = bool(fallback) and fallback != primary_model and now >= _fallback_bad_until.get(fallback, 0.0)
    if not fallback_ok:
        return await _hedged(lambda: chat(messages, role=role, **kwargs))
    if now < _primary_down_until.get(key, 0.0):
        try:
            return await chat(messages, role=role, **{**kwargs, "model": fallback})
        except AIError as exc:
            _fallback_bad_until[fallback] = time.monotonic() + FALLBACK_COOLDOWN
            logger.warning("AI fallback model %s failed (%s); using the primary only for a while", fallback, exc)
            return await _hedged(lambda: chat(messages, role=role, **kwargs))
    try:
        # Primary gets a short slice of the budget; the fallback keeps the rest.
        return await chat(messages, role=role, **{**kwargs, "timeout": min(total, PRIMARY_TIMEOUT)})
    except AIError as primary:
        _primary_down_until[key] = time.monotonic() + PRIMARY_COOLDOWN
        logger.warning("AI primary model failed (%s); using fallback for %ds", primary, int(PRIMARY_COOLDOWN))
        try:
            return await chat(messages, role=role, **{**kwargs, "model": fallback})
        except AIError as exc:
            _fallback_bad_until[fallback] = time.monotonic() + FALLBACK_COOLDOWN
            logger.warning("AI fallback model %s failed (%s); retrying the primary with the full budget", fallback, exc)
            return await _hedged(lambda: chat(messages, role=role, **kwargs))
