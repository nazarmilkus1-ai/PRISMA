"""/pp — PRISMA Points balance, history, transfers; /pp give — staff correction."""
from __future__ import annotations

from html import escape

from aiogram import F, Router, types
from aiogram.types import InlineKeyboardButton, InlineKeyboardMarkup
from aiogram.filters import Command, CommandObject

from db.rpc import bot_pp_hub, bot_check_admin_permission, bot_event_payout, bot_event_set_fee, bot_pp_adjust, bot_pp_history, bot_pp_transfer
from services import points
from utils.permissions import DENIED_MESSAGE, is_admin_mode, is_approved

router = Router(name="points")


@router.message(Command("pp", "points", "баланс"), lambda m: m.chat.type == "private")
async def cmd_pp(message: types.Message, command: CommandObject):
    uid = message.from_user.id
    if not await is_approved(uid):
        await message.answer(DENIED_MESSAGE)
        return
    args = (command.args or "").split()
    sub = args[0].lower() if args else ""

    if sub in {"send", "перевод", "отправить"}:
        amount = points.parse_amount(args[2]) if len(args) >= 3 else None
        if len(args) < 3 or amount is None:
            await message.answer("Формат: <code>/pp send @ник 50</code>", parse_mode="HTML")
            return
        result = await bot_pp_transfer(uid, args[1], amount)
        data = result.data if isinstance(result.data, dict) else {}
        if result.error or not data.get("success"):
            await message.answer("❌ " + points.error_text(data.get("error")))
            return
        await message.answer(
            f"✅ Переведено <b>{points.fmt(amount)} PP</b> → {escape(str(data.get('to') or args[1]))}.\n"
            f"Баланс: <b>{points.fmt(data.get('balance'))} PP</b>", parse_mode="HTML")
        return

    if sub in {"payout", "eventfee"}:
        allowed = await is_admin_mode(uid)
        if allowed:
            check = await bot_check_admin_permission(uid, "economy.manage")
            allowed = not check.error and bool(check.data)
        if not allowed:
            await message.answer("Нужен режим админа и право economy.manage.")
            return
        if sub == "eventfee":
            fee = points.parse_amount(args[2]) if len(args) >= 3 else None
            if fee is None and len(args) >= 3 and args[2] == "0":
                fee = 0
            if len(args) < 3 or fee is None or fee < 0:
                await message.answer("Формат: <code>/pp eventfee slug-события 10</code> (0 — бесплатно).", parse_mode="HTML")
                return
            result = await bot_event_set_fee(uid, args[1], fee)
        else:
            if len(args) < 3:
                await message.answer("Формат: <code>/pp payout slug-события @победитель</code>", parse_mode="HTML")
                return
            result = await bot_event_payout(uid, args[1], args[2])
        data = result.data if isinstance(result.data, dict) else {}
        if result.error or not data.get("success"):
            await message.answer("❌ " + points.error_text(data.get("error")))
            return
        if sub == "eventfee":
            await message.answer(f"✅ Взнос события «{escape(str(data.get('event')))}»: <b>{points.fmt(data.get('fee'))} PP</b>", parse_mode="HTML")
        else:
            await message.answer(
                f"🏆 Приз выплачен: <b>{points.fmt(data.get('prize'))} PP</b> "
                f"(пул {points.fmt(data.get('pool'))}, комиссия проекта {points.fmt(data.get('commission'))}).", parse_mode="HTML")
        return

    if sub in {"give", "выдать"}:
        allowed = await is_admin_mode(uid)
        if allowed:
            check = await bot_check_admin_permission(uid, "economy.manage")
            allowed = not check.error and bool(check.data)
        if not allowed:
            await message.answer("Нужен режим админа и право economy.manage.")
            return
        amount = points.parse_amount(args[2]) if len(args) >= 3 else None
        if len(args) < 3 or amount is None or amount == 0:
            await message.answer("Формат: <code>/pp give @ник +100 причина</code> (минус — списать).", parse_mode="HTML")
            return
        result = await bot_pp_adjust(uid, args[1], amount, " ".join(args[3:]) or None)
        data = result.data if isinstance(result.data, dict) else {}
        if result.error or not data.get("success"):
            await message.answer("❌ " + points.error_text(data.get("error")))
            return
        await message.answer(f"✅ Готово. Новый баланс игрока: <b>{points.fmt(data.get('balance'))} PP</b>", parse_mode="HTML")
        return

    if sub not in {"history", "история"}:
        await _send_hub(message, uid)
        return
    result = await bot_pp_history(uid, 10)
    data = result.data if isinstance(result.data, dict) else {}
    if result.error or not data.get("success"):
        await message.answer("❌ " + points.error_text(data.get("error")))
        return
    await message.answer(points.render_history(data) + "\n\n" + points.HELP.split("\n", 1)[1].split("\n\n")[0], parse_mode="HTML")


_HUB_KEYS = InlineKeyboardMarkup(inline_keyboard=[
    [InlineKeyboardButton(text="🧾 История", callback_data="pp:history"), InlineKeyboardButton(text="🔄 Обновить", callback_data="pp:hub")],
    [InlineKeyboardButton(text="🏠 Меню", callback_data="menu:back")],
])


async def _send_hub(message: types.Message, uid: int, edit: bool = False):
    result = await bot_pp_hub(uid)
    data = result.data if isinstance(result.data, dict) else {}
    if result.error or not data.get("success"):
        await message.answer("❌ " + points.error_text(data.get("error")))
        return
    text = points.render_hub(data)
    if edit:
        try:
            await message.edit_text(text, parse_mode="HTML", reply_markup=_HUB_KEYS)
            return
        except Exception:
            pass
    await message.answer(text, parse_mode="HTML", reply_markup=_HUB_KEYS)


@router.callback_query(F.data == "pp:hub")
async def pp_hub_button(callback: types.CallbackQuery):
    await callback.answer()
    if callback.message and await is_approved(callback.from_user.id):
        await _send_hub(callback.message, callback.from_user.id, edit=True)
    elif callback.message:
        await callback.message.answer(DENIED_MESSAGE)


@router.callback_query(F.data == "pp:history")
async def pp_history_button(callback: types.CallbackQuery):
    await callback.answer()
    if not callback.message or not await is_approved(callback.from_user.id):
        return
    result = await bot_pp_history(callback.from_user.id, 10)
    data = result.data if isinstance(result.data, dict) else {}
    if result.error or not data.get("success"):
        await callback.message.answer("❌ " + points.error_text(data.get("error")))
        return
    back = InlineKeyboardMarkup(inline_keyboard=[[InlineKeyboardButton(text="⬅️ К PP", callback_data="pp:hub")]])
    await callback.message.edit_text(points.render_history(data), parse_mode="HTML", reply_markup=back)
