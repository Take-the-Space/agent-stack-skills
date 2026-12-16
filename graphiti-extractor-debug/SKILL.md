---
name: graphiti-extractor-debug
scope: infra
description: Отладка фонового экстрактора памяти (opencode-graphiti-extractor → graphiti-mcp → FalkorDB): эпизод не появляется в графе, плагин молчит, дебаунс не дорабатывает. Использовать, когда автосбор памяти не срабатывает или факты не находятся поиском.
disable-model-invocation: true
---

# graphiti-extractor-debug

Отладка фонового экстрактора памяти ассистента (opencode-graphiti-extractor → graphiti-mcp → FalkorDB).
Подтверждено 2026-12-07 (инцидент «extractor не дорабатывает»).

## Архитектура

```
opencode sessions → плагин extractor (durable outbox в storage, saga по session)
  → MCP graphiti-memory add_memory → queue_service (in-memory asyncio.Queue)
  → graphiti-core add_episode → LLM (Sail GLM-5.3-Flash) + embedder (CF worker)
  → FalkorDB (redis-cli -p 6379, GRAPH.RO_QUERY <GROUP_ID>)
```

Ключевые пути:
- лог graphiti: `/root/oc-memory/logs/graphiti.log` (это главный источник правды)
- лог плагина: `~/.config/opencode/graphiti-extractor.log` (queued/submitted)
- конфиг LLM: `/root/oc-memory/graphiti-mcp/config/config.yaml` (max_tokens!)
- env: `/root/oc-memory/graphiti.env`
- клиент LLM: `/root/oc-memory/venv/lib/python3.11/site-packages/graphiti_core/llm_client/openai_generic_client.py`
- патчи клиента уже вносились прямо в venv (DIAG-логирование, инъекция completion_window) —
  при обновлении graphiti-core в venv патчи слетят.

## Признаки деградации (не верить на слово «мёртв»!)

- «в графе ничего» — проверять ЧЕРЕЗ FalkorDB, а не get_episodes (он сортирует не по времени):
  `redis-cli -p 6379 GRAPH.RO_QUERY <GROUP_ID> "MATCH (n:Entity) WITH n,n.created_at AS c ORDER BY c DESC LIMIT 5 RETURN n.name,c"`
  Эпизоды: `MATCH (e:Episodic) ... RETURN e.name, e.created_at`. Лейблы: Entity, Episodic, Community, Saga.
- статистика: `tools.memory({mode:"stats"})` → outbox pending/submitted/verified/dead.
- В логе graphiti паттерны: `LLM returned an empty response` (контент пуст),
  JSONDecodeError («Unterminated string» — усечённый JSON), queue_service `Failed to process episode`.

## Инцидент 2026-12-07: root cause и фикс

GLM-5.3-Flash на больших промптах выгружает ВЕСЬ вывод в `reasoning_content`
(33k+ символов ~ 9k токенов) → `finish=length` → `content=''` → EmptyResponseError →
эпизод выбрасывался (4 ретрая безрезультатно). С 1 ноября — сплошные потери,
эпизоды терялись, хотя «200 OK» в httpx-логе (обманчиво).

Фикс:
1. `config.yaml`: `llm.max_tokens: 8192 → 32000` (лимит выхода 131072 на Go).
2. Патч openai_generic_client: инъекция `metadata.completion_window` из env
   `LLM_COMPLETION_WINDOW` — ПРОВЕРЕНО И ОТМЕНЕНО: balanced при max_tokens=32000
   вешает запрос на >10 мин (SDK-ретраи по 600 с, ~30 мин/вызов). Graphiti остаётся на asap.
3. Мёртвые env-переменные: `LLM_REASONING_EFFORT` нигде не читается
   (reasoning_effort инжектится только для моделей o1/o3/gpt-5 в factories.py).
   `GRAPHITI_LLM_TIMEOUT` теперь читается патчем клиента (timeout + max_retries=0,
   иначе SDK молча ретраит 3×600 с).

## Переход на OpenCode Go (2026-12-07)

LLM graphiti переведён с Sail на шлюз подписки OpenCode Go:
- endpoint: `https://opencode.ai/inference/go/openai/v1` (chat-completions)
- model: `glm-5.3-flash` (go-имя; НЕ `zai-org/GLM-5.3-Flash` — будет 400 "isn't included")
- ключ: OAuth access-токен консоли OpenCode из `/root/.local/share/opencode/opencode.db`,
  таблица `credential`, строка label='Personal' → поле `.access` (expire ~2027-01-15);
  записан в `graphiti.env` как `LLM_API_KEY`. Для продления после expire — обновить токен из БД.
- Шлюз ТРЕБУЕТ заголовок `x-opencode-session` (иначе MissingSessionID) — патч клиента
  добавляет его из env `OPENCODE_SESSION_ID`; User-Agent тоже клиентский (`OPENCODE_CLIENT_UA`).
- json_schema работает, скорость ~5 с/вызов, reasoning крошечный (на Sail — 33k+ символов).
- Peak-множитель ×2 пн-пт 01:00-04:00 и 06:00-10:00 UTC — массовые прогоны делать в off-peak.
- Метаданные модели: https://opencode.ai/inference/go/v1/models (без auth); usage:
  /inference/go/v1/usage. glm-5.3-flash: monthly allowance go=$60, цена $0.15/$0.5 за 1М.
- Тест сессии: ответ несёт `usage.opencode.billing_source == "go"`, `cost: 0` внутри allowance.

## Фильтрация субагентских сессий (2026-12-07)

Пользователь потребовал: извлекать только из сессий, где он сам разговаривает.
Патчи плагина (`/root/oc-memory/opencode-graphiti-extractor`):
- `src/config.ts`: опция `allowAgents` (default ["assistant","build"]).
- `src/index.ts` capture(): перед захватом `ctx.session.get({sessionID})`;
  skip если `parentID` задан ИЛИ agent вне allowlist. Лог: `capture skip: subagent session`.
- `src/outbox.ts`: состояние `skipped` — инертное (drain/verify/redrive не трогают).
- Backfill-классификация: по `session_v2` (sqlite `/root/.local/share/opencode/opencode.db`):
  subagent = parent_id НЕ NULL или agent ∈ {architect,coder,explore,general,qa};
  пользовательские = agent ∈ {None, assistant, build} без parent. 435 помечены skipped.
- Плагин перезагружается сам при правке `opencode.json` (watcher); правки TS подхватываются.

## Восстановление outbox

У плагина durable outbox в opencode.db (kv, ключи `plugin:<hex>graphiti-extractor:outbox:<uuid>`).
Состояния: pending/submitted/verified/dead/skipped. Redrive: `tools.memory({mode:"redrive"})`
(cutoff 10 мин) — или напрямую UPDATE kv: submitted/dead → pending, attempts=0.
Пайплайн: worker.drain шлёт ≤6 эпизодов/мин в graphiti-очередь (in-memory!) —
убийство graphiti теряет очередь, но плагин помечает stale и redrive возвращает.

## Метод диагностики (был быстрый и точный)

1. DIAG-патч в openai_generic_client.py: в ветке `if not result` логировать
   `finish_reason, len(reasoning_content), max_tokens, размер промпта, response_format type`.
   Перезапуск graphiti: `pgrep -f graphiti-mcp/main.py | xargs -r kill` — супервизор поднимет сам
   (health-check циклом, ~20–40 с до healthy).
2. Репро запроса «как у graphiti» — сгенерировать РЕАЛЬНЫЙ промпт из venv:
   `graphiti_core.prompts.extract_nodes.extract_message(ctx)` + pydantic-схема
   `ExtractedEntities.model_json_schema()` из `graphiti_core.utils.maintenance.node_operations`
   → curl в Sail с ключом из opencode.json (не печатать ключ!).
3. Открытый ключ Sail: `python3 -c "import json;print(json.load(open('/root/.config/opencode/opencode.json'))['providers']['sail']['settings']['apiKey'])"` — только в переменную, не в вывод.
4. Восстановление потерянных эпизодов: у плагина durable outbox; зависшие в `submitted`
   (не верифицировано против свежих эпизодов графа) → `tools.memory({mode:"redrive"})`
   переотправит (cutoff 10 мин, `worker.verify()` + `drain()`).
5. Тест починки: `add_memory` тестового эпизода → в логе дождаться
   `Successfully processed episode`, потом проверить узел в FalkorDB.

## Грабли

- `200 OK` от Sail не значит, что extraction удался — content может быть пуст.
- `httpx` логирует запрос ТОЛЬКО после ответа: висящий вызов молчит; дефолтный таймаут openai SDK 600 с.
- Тестовые эпизоды от add_memory имеют uuid=None — «Processing episode None» это норма.
- Скорость: с бюджетом 32k и balanced-окном один эпизод обрабатывается минуты (reasoning тяжёлый).
