"""PRISMA Points (PP): text for the bot. All money logic lives in the database (private.pp_apply)."""
from __future__ import annotations

import html
import logging

logger = logging.getLogger(__name__)

_ERRORS = {
    "USER_NOT_FOUND": "Профиль не найден. Сначала /start.",
    "TARGET_NOT_FOUND": "Не нашёл такого игрока (укажи @username или ник в игре).",
    "SELF_TRANSFER": "Себе переводить нельзя.",
    "INVALID_AMOUNT": "Сумма должна быть целым числом от 1 до 100 000.",
    "NOT_A_MEMBER": "Переводить PP могут только участники с одобренной заявкой.",
    "INSUFFICIENT_PP": "Не хватает PP.",
    "PERMISSION_DENIED": "Нет права управлять PP.",
    "EVENT_NOT_FOUND": "Событие не найдено (укажи slug или id).",
    "FEES_ALREADY_PAID": "Взносы уже оплачены по другой цене — менять нельзя.",
    "ALREADY_PAID": "Приз за это событие уже выплачен.",
    "WINNER_NOT_PARTICIPANT": "Победитель должен быть участником события.",
}

_KINDS = {
    "transfer_in": "перевод от игрока", "transfer_out": "перевод игроку", "event_fee": "взнос в ивент",
    "event_prize": "приз ивента", "shop": "магазин", "sell": "продажа ресурсов", "reward": "награда",
    "admin": "корректировка", "refund": "возврат", "commission": "комиссия проекта",
}


def error_text(code: object) -> str:
    return _ERRORS.get(str(code), "Не получилось. Попробуй позже.")


def has_error(err: object, code: str) -> bool:
    """RPC exceptions arrive as text that contains the code; JSON errors arrive as the bare code."""
    return code in str(err)


def fee_label(row: dict) -> str:
    fee = row.get("entry_fee_pp") if isinstance(row, dict) else None
    try:
        fee = int(fee or 0)
    except (TypeError, ValueError) as exc:
        logger.error("Failed to parse fee: %s", exc)
        fee = 0
    return f"{fee:,} PP".replace(",", " ") if fee > 0 else "бесплатно"


def fmt(value: object) -> str:
    try:
        return f"{int(value):,}".replace(",", " ")
    except (TypeError, ValueError) as exc:
        logger.error("Failed to format value %s: %s", value, exc)
        return "0"


def parse_amount(raw: str | None) -> int | None:
    if raw is None:
        return None
    raw = raw.strip().replace(" ", "")
    digit_part = raw.lstrip("+-")
    if digit_part.isascii() and digit_part.isdigit():
        return int(raw)
    return None


def render_history(data: dict) -> str:
    lines = [f"💎 <b>Баланс: {fmt(data.get('balance'))} PP</b>"]
    items = data.get("items") or []
    if not items:
        lines.append("\nОпераций пока нет.")
    else:
        lines.append("\n<b>Последние операции</b>")
        for row in items:
            delta = int(row.get("delta") or 0)
            sign = "+" if delta > 0 else "−"
            what = _KINDS.get(str(row.get("kind")), str(row.get("kind")))
            note = f" — {html.escape(str(row['note']))}" if row.get("note") else ""
            lines.append(f"{sign}{fmt(abs(delta))} PP · {what}{note}")
    return "\n".join(lines)


HELP = (
    "💎 <b>PRISMA Points (PP)</b>\n"
    "/pp — баланс и последние операции\n"
    "/pp send @ник 50 — перевести PP игроку\n\n"
    "Взнос за ивент списывается при записи и возвращается, если отменить запись до старта.\n\n"
    "PP тратятся на взносы в ивенты, косметику и улучшения; получать их можно за ивенты, задания и продажу ресурсов."
)


def render_hub(data: dict) -> str:
    """The PP hub card: balance, rewards, bank and exchange in one short message."""
    daily = data.get("daily") or {}
    bank = data.get("bank") or {}
    market = data.get("market") or {}
    lines = [f"💰 <b>PRISMA Points: {fmt(data.get('balance'))} PP</b>", ""]
    if daily.get("available"):
        lines.append(f"🎁 Ежедневная награда готова: <b>{fmt(daily.get('reward'))} PP</b> — заберите в игре командой /daily")
    else:
        lines.append(f"🎁 Ежедневная награда уже получена, серия: {fmt(daily.get('streak'))}")
    days, need = int(daily.get("week_days") or 0), int(daily.get("weekly_needed") or 4)
    if daily.get("weekly_available"):
        lines.append(f"📅 Недельная награда готова: <b>{fmt(daily.get('weekly_reward'))} PP</b> (команда /daily в игре)")
    else:
        lines.append(f"📅 Неделя: {min(days, need)} из {need} дней")
    lines.append("")
    deposits = int(bank.get("deposits") or 0)
    if deposits:
        ready = int(bank.get("matured") or 0)
        lines.append(f"🏦 Банк: {fmt(bank.get('open_total'))} PP во вкладах ({deposits})" + (f", готово к выдаче: {ready}" if ready else ""))
    else:
        lines.append("🏦 Банк: вкладов нет (7 дней — 3%, 30 дней — 15%), команда /bank в игре")
    change = float(market.get("change_pct") or 0)
    sign = "+" if change > 0 else ""
    line = f"📈 Биржа: курс <b>{market.get('price')} PP</b> ({sign}{change}% за сутки)"
    if int(market.get("units") or 0):
        line += f", у вас {fmt(market.get('units'))} ед. ≈ {fmt(market.get('value'))} PP"
    lines.append(line)
    lines.append("\nТорговля и вклады — в игре (/market, /bank) и на сайте в кабинете.")
    return "\n".join(lines)
