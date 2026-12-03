"""What the navigator knows: only public product facts, never database rows."""
import os
import re

import config
from handlers.help import SECTIONS
from utils.rules import RULES

_TAG = re.compile(r"<[^>]+>")

ABOUT = (
    "PRISMA — сообщество Minecraft-сервера с whitelist. Через Telegram-бота подают заявку, "
    "получают решение и пользуются сообществом: профиль, топ, кланы, ивенты, рынок, голосования, жалобы. "
    "Сайт: /wiki (Wiki), /rules (правила), /apply (заявка), вход через Telegram. "
    "Доступ на сервер даётся после одобрения заявки; ник Minecraft указывается в заявке или командой /link."
)

MENU = (
    "Главное меню бота (/start): Профиль, Сервер, Топ, Ивенты, Кланы, Рынок, Новости, Голосования, "
    "Жалоба, Поддержка, Уведомления, Ещё (статистика, достижения, Player Battle, команды Minecraft, Java Auth). "
    "/guide — пошаговый чек-лист «что дальше»."
)


GAME = (
    "Внутриигровая экономика (Paper-плагин PRISMA): валюта PRISMA Points (PP). Команды в игре: /menu — главное меню, /pp — баланс и магазин PP "
    "(эффекты, баффы, уникальные чары, аксессуары), /daily — ежедневные и недельные награды, /bank — вклады под процент (7 и 30 дней), "
    "/market — биржа с графиком цены (покупка и продажа единиц за PP, комиссия 2%), /orders — доска заказов (игроки заказывают ресурсы за PP), "
    "/bounty — охота за головами (только для тех, кто сам включил участие), /story — сюжетные главы, контракты и сезонные события "
    "(Нижний мир открывается с 4-й главы, Энд с 6-й), /profile — карточка игрока и статистика, /worldmap — карта мира. "
    "Банк и биржа есть и на сайте в личном кабинете (Банк PP, Биржа PP). PP не выдаются просто так: награды небольшие и ограничены."
)


def current_notes() -> str:
    """Operator-written facts about the project's CURRENT state (env AI_PROJECT_NOTES), e.g. «сервер ещё не открыт»."""
    notes = (os.getenv("AI_PROJECT_NOTES") or "").strip()
    return f"АКТУАЛЬНО СЕЙЧАС (фон: упоминай, только если спрашивают про сервер, запуск, IP или доступ): {notes}" if notes else ""


def _server_facts() -> str:
    """Addresses only when they are really configured; never invent them."""
    parts = ["Bedrock-игроки заходят через Floodgate: их Minecraft-ник начинается с точки (например .Nick)."]
    java = (config.MINECRAFT_JAVA_ADDRESS or "").strip()
    bedrock = (config.MINECRAFT_BEDROCK_ADDRESS or "").strip()
    if java:
        parts.append(f"Адрес Java: {java}")
    if bedrock:
        parts.append(f"Адрес Bedrock: {bedrock} (порт {config.MINECRAFT_BEDROCK_PORT})")
    if java or bedrock:
        parts.append("Онлайн, версия и адреса всегда актуальны в боте: Сервер (кнопка в меню).")
    else:
        parts.append("Адрес сервера пока НЕ опубликован. Не говори, что IP можно найти в боте или на сайте, и не обещай, что его выдадут после одобрения заявки; "
                     "скажи, что адрес объявят дополнительно, когда сервер откроется.")
    return " ".join(parts)


def _plain(text: str) -> str:
    return _TAG.sub("", text)


def build_knowledge() -> str:
    parts = [current_notes(), ABOUT, MENU, GAME, _server_facts(), "Правила:"]
    parts = [x for x in parts if x]
    parts += [f"{i}. {title}: {body}" for i, (title, body) in enumerate(RULES, 1)]
    parts.append("Команды по разделам:")
    for key, (title, body) in SECTIONS.items():
        if key == "admin":
            continue  # staff commands are not shown to normal users
        parts.append(f"{_plain(title)}\n{_plain(body)}")
    return "\n".join(parts)
