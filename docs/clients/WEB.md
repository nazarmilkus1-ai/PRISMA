# Сайт (apps/web)

Один Next.js-приложение. Данные только через RPC из `contracts/rpc.json`; серверные компоненты и Server Actions вызывают функции от имени пользователя, ключ `service_role` на сайте не используется.

## Карта страниц
| Группа | Путь | Что показывает | RPC |
| --- | --- | --- | --- |
| Публичная | `/` | статус сервера, как зайти, число участников | `pub_overview` |
| | `/rules`, `/faq`, `/wiki`, `/wiki/[slug]` | страницы контента | `pub_page`, `pub_pages` |
| | `/news` | новости | `pub_news` (этап M2) |
| | `/login`, `/register` | вход и создание учётной записи | Supabase Auth + `app_register` |
| Кабинет | `/app` | обзор: баланс, награды, задание сюжета | `app_me`, `app_pp_summary`, `app_story_status` |
| | `/app/apply` | анкета | `app_submit_application` |
| | `/app/link` | привязка Telegram и Minecraft кодом | `app_create_link_code` |
| | `/app/pp` | баланс, история, перевод | `app_pp_summary`, `app_pp_send` |
| | `/app/story` | кампания, журнал | `app_story_status` |
| | `/app/clans`, `/app/events`, `/app/support` | соцчасть | M5+ |
| Панель | `/staff` | очередь работы: анкеты, жалобы, обращения | `staff_list_applications` |
| | `/staff/applications` | рассмотрение анкет | `staff_review_application` |
| | `/staff/members` | карточка участника, санкции, роли | `staff_issue_sanction`, `staff_revoke_sanction`, `staff_grant_role` |
| | `/staff/economy` | корректировки PP | `staff_pp_adjust` |
| | `/staff/content` | страницы и знания ассистента | `staff_save_page` |
| | `/staff/audit` | журнал действий | `staff_audit` (M2) |
| | `/staff/settings` | настройки и модули | `staff_settings` (M2) |

Группы маршрутов `(public)`, `(member)`, `(staff)`. Кабинет закрыт входом, панель дополнительно проверяет права на сервере: меню строится из списка прав, а не из ролей.

## Правила
- Гостям видно только публичную часть (правила, вики, новости, статус). Решение о том, показывать ли гостям экономику, принимает владелец и меняется одним флагом.
- Любая ошибка RPC отображается человеческим текстом из таблицы кодов (`NAME_TAKEN`, `INSUFFICIENT_FUNDS`, …), коды лежат в `packages/ui/errors.ts`.
- Форматы: PP целыми числами, даты по часовому поясу пользователя, язык `ru` (англоязычный вариант по флагу).
- Доступность: фокус виден, контраст не ниже AA, всё управляется с клавиатуры.
- Тесты: компоненты (Vitest), сквозные сценарии (Playwright): регистрация → анкета → одобрение → привязка → перевод PP.
