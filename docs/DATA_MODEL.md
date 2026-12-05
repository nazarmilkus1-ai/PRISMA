# ORVEX 3.0.0: модель данных

Правила для всех таблиц: первичный ключ `uuid` (если не сказано иное), `created_at timestamptz`, удаление «мягкое» только там, где нужна история. RLS включён, политик нет (доступ только через RPC). Деньги и PP хранятся целыми числами.

## core
- `members` — участник: `id`, `display_name`, `status` (`applicant|member`), `locale`, `joined_at`. Блокировка — это санкция `ban`, а не статус: срок и снятие хранятся в `sanctions`.
- `identities` — привязки: `member_id`, `kind` (`web|telegram|minecraft_java|minecraft_bedrock`), `external_id`, уникально по `(kind, external_id)`.
- `link_codes` — одноразовые коды привязки: `member_id`, `code_hash`, `purpose`, `expires_at`, `used_at`.
- `applications` — анкеты: `member_id`, `answers jsonb`, `status`, `reviewed_by`, `reviewed_at`, `note`.
- `roles`, `permissions`, `role_permissions`, `member_roles` — роли и права.
- `sanctions` — предупреждения, муты, баны: `member_id`, `kind`, `reason`, `issued_by`, `expires_at`, `revoked_at`.

## economy
- `accounts` — счёт: `member_id`, `kind` (`member|treasury|bank_pool`), `balance bigint` (не меньше нуля для участников).
- `ledger` — двойная запись: каждая операция = две строки `(account_id, delta)` с одним `tx_id`, сумма по `tx_id` равна нулю. Поля: `kind`, `ref`, `idempotency_key`, `actor_id`, `note`.
- `shop_items`, `shop_sections`, `purchases` — магазин и выдача (через outbox).
- `rewards_daily`, `rewards_claims` — ежедневная и недельная награда: параметры в таблице, а не в коде.
- `bank_plans`, `bank_deposits` — вклады; ставка фиксируется в момент открытия.
- `market_ticks`, `market_positions`, `market_trades` — биржа.
- `orders`, `bounties` — заказы и награды за голову (участие по желанию).
- Все параметры экономики (комиссии, лимиты) лежат в `ops.settings`, а не вшиты в функции.

## story
- `chapters`, `quests`, `quest_steps` — кампания: шаги типов `kill|mine|deliver|visit_dimension|visit_place|talk|find|puzzle|boss`.
- `quest_progress` — прогресс участника по шагам.
- `journal_entries` — найденные записи, письма, воспоминания (показываются на сайте и в игре).
- `story_items`, `titles`, `member_titles` — сюжетные предметы, титулы, косметика.
- `seasons`, `season_quests` — сезонные события со своей временной зоной.
- `npcs`, `npc_dialogs` — персонажи и реплики по условиям прогресса.

## social
- `clans`, `clan_members`, `clan_invites`; `events`, `event_entries`; `polls`, `poll_votes`; `news`; `reports` (жалобы); `support_threads`, `support_messages`.

## content
- `pages` (правила, FAQ, вики) с версиями `page_versions`; `knowledge` — факты для ИИ-помощника (источник и дата).

## ops
- `outbox` — события для клиентов: `topic`, `payload`, `target` (`bot|plugin|web`), `status`, `attempts`, `available_at`.
- `audit_log` — действия персонала: кто, что, над кем, причина, до/после.
- `settings` — типизированные настройки с историей изменений.
- `modules` — флаги модулей (`economy`, `story`, `market`, …) для включения по этапам.
- `rate_limits`, `job_runs` — ограничения и учёт фоновых задач.

## Примеры инвариантов (покрываются SQL-тестами)
1. Сумма `ledger.delta` по любому `tx_id` равна нулю.
2. Баланс участника никогда не отрицательный.
3. Повтор операции с тем же `idempotency_key` не создаёт новой проводки.
4. Участник со статусом не `member` не может тратить, торговать и получать награды.
5. Награда по заданию выдаётся один раз на участника и шаг.


## Состояние реализации
Миграции `db/migrations/0001…0006` реализуют `ops`, `core`, `economy` (счета, двойная запись, награды, переводы), `story` (движок заданий, главы, журнал, сезоны) и таблицы `social` и `content`. Банк, биржа, магазин, заказы и награды за голову добавляются на этапе M5 поверх той же функции `economy.post`. Проверки: `tools/db-test.sh` (тесты и архитектурные правила), `tools/gen_contracts.py --check` (контракты).
