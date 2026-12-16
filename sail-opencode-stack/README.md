# sail-opencode-stack

Скилл для OpenCode: разворачивание и эксплуатация персонального OpenCode-стека на
Sail Sailbox — веб-дашборд за TLS-эджем Sail, авторизация по паролю, супервизор v3
(сервис + память L1/L2), sail CLI на боксе, орг-секреты через egress-инъекцию,
пайплайн оркестрации «ассистент → архитектор → воркеры → QA».

Это **чистый шаблон**: никаких данных владельца — ни проектов, ни истории
диалогов, ни памяти графа, ни секретов/ID/доменов. Всё, что относится к
конкретной инсталляции, подставляется при деплое из плейсхолдеров
(`<SAILBOX_ID>`, `<ASSISTANT_NAME>`, `<WORKSPACE_ROOT>`, `<GROUP_ID>`,
`<EGRESS_POLICY_ID>`, `PASTE_*`, `CHANGE_ME_*`).

Вся инструкция — в [SKILL.md](SKILL.md). Канонические конфиги (без секретов) — в [assets/](assets/).

## Быстрый старт

```bash
sail box create --app <app-имя> --name <имя-бокса> --port 42617
# дальше — строго по SKILL.md, шаги 2–10
```

## Структура

```
SKILL.md                        — полная инструкция развёртывания и эксплуатации
assets/opencode.json            — конфиг OpenCode (вставить свой SAIL_API_KEY)
assets/oc.env.example           — пароль дашборда (OPENCODE_PASSWORD)
assets/agents/assistant.md      — ассистент-оркестратор (primary)
assets/agents/architect.md      — архитектор (subagent: SPEC → воркеры → QA)
assets/agents/coder.md          — воркер-кодер (subagent)
assets/agents/qa.md             — воркер QA (subagent: ревью/фикс/доки/тесты)
assets/oc_super.sh              — супервизор v3 (сервис + redis/FalkorDB + graphiti-mcp + poller + чистка /tmp)
assets/oc-task-watch.sh         — авто-слип бокса только при отсутствии задач (подставить <SAILBOX_ID>)
assets/oc-model-schedule.sh     — опционально: расписание моделей по часам (свои модели/окна)
assets/oc-profile.sh            — опционально: переключатель профилей конфигурации (профили создаёт владелец)
assets/graphiti-memory.md       — instructions для MCP graphiti-memory
assets/memory/graphiti.env.example    — env graphiti-mcp (LLM + embedder)
assets/memory/journal/          — L1 журнал: poller.py (тейл opencode.db → SQLite FTS5) + journal_mcp.py
assets/memory/graphiti-mcp/     — L2: graphiti-mcp сервер (127.0.0.1:8000/mcp/)
assets/memory/opencode-graphiti-extractor/ — плагин автосбора эпизодов (debounce 60 с)
```

Перед заливкой вставить реальные значения вместо плейсхолдеров
(`PASTE_SAIL_API_KEY`, `PASTE_OPENROUTER_KEY`, `CHANGE_ME_STRONG_PASSWORD`).

## Что скилл не делает

Не переносит и не создаёт: проекты и воркспейс, историю диалогов
(`opencode.db`, `journal.db`), память Graphiti, чужие скиллы и профили, секреты
и идентификаторы предыдущего владельца. Новая копия стартует пустой — см.
раздел «Чистота копий» в SKILL.md.
