# ORVEX 3.0.0

Платформа Minecraft-сообщества: сайт, Telegram-бот, плагин Paper и база данных. Проект собран с нуля, без наследия PRISMA 2.x: новая схема данных, новые контракты, новый дизайн.

- Архитектура: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- Модель данных: [docs/DATA_MODEL.md](docs/DATA_MODEL.md)
- Дизайн (стиль панели Pelican): [docs/DESIGN.md](docs/DESIGN.md)
- Решения и их причины: [docs/DECISIONS.md](docs/DECISIONS.md)
- План этапов: [docs/ROADMAP.md](docs/ROADMAP.md)
- Клиенты: [сайт](docs/clients/WEB.md), [бот](docs/clients/BOT.md), [плагин](docs/clients/PLUGIN.md), [ИИ-помощник](docs/clients/ASSISTANT.md)

## Проверки
```
./tools/db-test.sh               # миграции + SQL-тесты + архитектурные правила (нужен локальный Postgres)
python3 tools/gen_contracts.py   # пересобрать contracts/rpc.json и SDK
./tools/scan-secrets.sh
./tools/check-version.sh
```

Статус: фаза проектирования (3.0.0-alpha.0). Старый PRISMA 2.1.0 работает как есть и остаётся архивом до переключения.
