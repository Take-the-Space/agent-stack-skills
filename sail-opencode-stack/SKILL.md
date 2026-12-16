---
name: sail-opencode-stack
scope: infra
description: Развёртывание и эксплуатация персонального OpenCode-стека на Sail Sailbox — чистый шаблон без данных владельца. Веб-дашборд OpenCode v2 на 0.0.0.0:42617 за TLS-эджем Sail, авторизация по паролю (OPENCODE_PASSWORD, Basic auth), супервизор v3 (сервис + память L1/L2: журнал SQLite FTS5 + Graphiti/FalkorDB, автосбор эпизодов плагином opencode-graphiti-extractor, авто-слип по задачам, опциональное расписание моделей, профили конфигурации), sail CLI на боксе, орг-секреты через egress-инъекцию, пайплайн оркестрации ассистент → архитектор → воркеры → QA с SPEC/DOCS-шаблонами. Использовать при первичном развёртывании бокса, восстановлении после сбоя, настройке памяти/egress/секретов, рестартах и чистке, а также при любых opencode-специфичных граблях (конфиг, policies, агенты, плагины, MCP).
---

# OpenCode-стек на Sail

Скилл самодостаточен: конфиги, агенты, компоненты памяти и все фоновые скрипты
лежат в `assets/`. Плейсхолдеры (`<SAILBOX_ID>`, `<ASSISTANT_NAME>`,
`<WORKSPACE_ROOT>`, `<SKILLS_ROOT>`, `<GROUP_ID>`, `PASTE_*`, `CHANGE_ME_*`) подставляются при
деплое — в этой копии их значения намеренно отсутствуют.

Состав: сервис + веб-морда, супервизор, память L1/L2, опциональные расписание
моделей и профили конфигурации, пайплайн оркестрации. Личные данные владельца
(проекты, история диалогов, память графа, скиллы) скилл не создаёт и не
переносит — см. «Чистота копий».

## Принципы

- **Один серверный процесс** OpenCode на бокс (фоновый сервис); свой прокси/PWA
  не писать — UI встроен в serve, TLS терминирует Sail edge.
- **Супервизор — bash-цикл**: на Sailbox нет cron/systemd (PID 1 = `saild`);
  все долгоживущие процессы — под watch-циклом, беспризорных нет.
- **Конфиг не hot-reload'ится** — после правок рестарт сервиса.
- **Секреты на боксе не хранятся** (кроме apiKey sail в opencode.json и
  sail.env, оба 600): орг-ключи вставляются egress-политикой в исходящие
  HTTPS-заголовки.
- **Экономика**: бокс ~$0.011/ч при 24/7; неактивный бокс — `pause`/`sleep`.
- Общение с пользователем — по-русски; модель основного агента не менять
  без прямой просьбы.

## Что получается в итоге

Один Sailbox, на котором живут:

- **Веб-дашборд** OpenCode v2 на `0.0.0.0:42617`, наружу — через TLS-эдж Sail
  (`https://sb-<id-с-дефисами>-42617.sail.box`); вход по паролю.
- **Фоновый сервис** (`opencode service` → процесс `opencode serve --service`),
  настройки в `/root/.config/opencode/service.json` (hostname/port переживают рестарты).
- **Супервизор v3** `/root/oc_super.sh` (10-секундный цикл): watchdog сервиса
  (проверка `ss -ltn :42617`), redis+FalkorDB, graphiti-mcp, journal-poller,
  `oc-task-watch.sh` (авто-слип только когда нет задач), `oc-model-watch.sh`
  (появление новых моделей), ежечасная чистка `/tmp` (старше 48 ч, сокеты/fifo
  не трогаются). Хуки под личные сервисы владельца (релеи, боты, воркеры
  публикаций) в шаблон не входят — добавляются отдельными `start_*` функциями.
- **Память L1/L2**: журнал SQLite FTS5 (мгновенный поиск) + смысловой граф
  Graphiti (группа `<GROUP_ID>`, по умолчанию `default`), автосбор эпизодов
  плагином.
- **Расписание моделей** (опционально): `oc-model-schedule.sh` — переключает
  глобальный `model` по часам (например, подписка в off-peak, платный провайдер
  в peak); модели и окна задаются в начале скрипта, идемпотентно переписывает
  `model` в конфиге.
- **Профили конфигурации** (опционально): `oc-profile.sh status|<имя>` —
  переключает `opencode.json`, `agents/*.md` и расписание из
  `/root/.config/opencode/profiles/<имя>/`; профили создаёт владелец, в шаблоне
  их нет.
- **Sail CLI** на боксе — ассистент сам управляет боксами орги.
- **Воркспейс** `<WORKSPACE_ROOT>` (например `/root/workspace`) — одна
  папка = один проект OpenCode; создаётся пустым.
- **Пайплайн оркестрации**: ассистент → архитектор (SPEC) → воркеры → QA.

## Чистота копий

Скилл разворачивает **чистый** стек: одинаковая инфраструктура, никаких данных
предыдущего владельца. Это жёсткое правило, а не пожелание — частный случай общего
принципа «наше ↔ отдаваемое» (скилл `instance-vs-deliverable`).

**Скилл разворачивает:** конфиги, промпты агентов, супервизор и служебные
скрипты, код памяти, схему БД, инструкции.

**Скилл НИКОГДА не переносит и не создаёт от чужого имени:**
- проекты, воркспейс-файлы, каталоги/индексы проектов;
- историю диалогов (`opencode.db`, `journal.db`) и память графа (Graphiti);
- скиллы с наработками, профили конфигурации с чужими моделями;
- секреты, токены, apiKey, ID боксов/политик, домены, названия чужих
  сервисов и проектов.

Правила:

- В `assets/` только плейсхолдеры: `<SAILBOX_ID>`, `<BOX_NAME>`,
  `<ASSISTANT_NAME>`, `<WORKSPACE_ROOT>`, `<GROUP_ID>`, `<EGRESS_POLICY_ID>`,
  `PASTE_*`, `CHANGE_ME_*`. Реальные значения вставляются при деплое и нигде
  не коммитятся.
- Память (Graphiti, журнал) стартует пустой под нового владельца;
  `graphiti.env` — из `memory/graphiti.env.example`, группа — своя.
- Перед публикацией/передачей копии прогнать аудит (см. чек-лист, п. 10).

## Роли и модели (пример на моделях Sail; замени на свои)

| Роль | Модель | Задача |
|---|---|---|
| Ассистент (primary, `default_agent`) | `sail/glm-5.3-flash-balanced` | оркестратор: диалог, делегация |
| Архитектор (subagent, independent) | `sail/glm-5.3-balanced` (GLM-5.3) | декомпозиция, SPEC.md, спавн воркеров, приёмка |
| Воркеры (built-in general subagent или `opencode run`) | `sail/deepseek-v4.1-flash-1017-balanced` (text only) | код по SPEC |
| QA (subagent) | `sail/glm-5.3-flash` (effort high) | ревью/фикс/доки/тесты, DOCS.md |
| Компакция | `sail/glm-5.3-flash` | авто-компакция контекста |

Пайплайн проверен smoke'ом 30.10 (~3 мин/turn, полный гибрид ~$0.01 токенов).

## Шаг 1. Бокс

```bash
sail box create <имя>          # создать
sail box status <BOX_ID>       # state=running
```

Не занимать порты 10000/10001 (служебные у Sail CLI/туннелей). SSH не
обязателен — всё через `sail box exec`.

## Шаг 2. Установить OpenCode v2 (критично!)

**Два разных инсталлятора — главный грабель:**

- `https://opencode.ai/install` — ставит **только OpenCode 1** и отказывается
  ставить 2.x. Наш стек (V2-конфиг, `package: @opencode/ai/providers/...`)
  требует OpenCode 2.
- **`https://opencode.ai/v2/install`** — правильный, ставит v2.x.

```bash
sail box exec --user 0:0 <BOX_ID> bash -lc '
  curl -fsSL https://opencode.ai/v2/install | bash
  ln -sf /root/.opencode/bin/opencode /usr/local/bin/opencode
  opencode --version   # → v2.x
'
```

## Шаг 3. Конфиги, агенты, память

Залить файлы из `assets/` (удобно `sail box cp --user 0:0`; см. «Грабли» про
exec-бит и кириллицу) или heredoc'ом через exec:

| Файл из assets | Куда на боксе | Права |
|---|---|---|
| `opencode.json` | `/root/.config/opencode/opencode.json` | 600 |
| `oc.env.example` → отредактировать | `/root/.config/opencode/oc.env` | 600 |
| `agents/assistant.md` | `/root/.config/opencode/agents/assistant.md` | 644 |
| `agents/architect.md` | `/root/.config/opencode/agents/architect.md` | 644 |
| `graphiti-memory.md` | `/root/.config/opencode/graphiti-memory.md` | 644 |
| `memory/graphiti.env.example` → отредактировать | `/root/oc-memory/graphiti.env` | 600 |
| `memory/journal/{journal_mcp.py,poller.py}` | `/root/oc-memory/journal/` | 644 |
| `memory/graphiti-mcp/` | `/root/oc-memory/graphiti-mcp/` | — |
| `memory/opencode-graphiti-extractor/` | `/root/oc-memory/opencode-graphiti-extractor/` | — |
| `oc_super.sh` | `/root/oc_super.sh` | 755 (`chmod +x`!) |
| `oc-task-watch.sh` | `/root/oc-task-watch.sh` | 755 (авто-слип по задачам; подставить `<SAILBOX_ID>`) |
| `oc-model-schedule.sh` | `/root/oc-model-schedule.sh` | 755 (опционально: расписание моделей; свои модели/окна — в начале файла) |
| `oc-profile.sh` | `/root/oc-profile.sh` | 755 (опционально: переключатель профилей; профили создаёт владелец) |

Перед копированием вставить реальные значения вместо плейсхолдеров:
`PASTE_SAIL_API_KEY` (в `opencode.json` и `graphiti.env`), `PASTE_OPENROUTER_KEY`
(эмбеддер; у Sail нет `/v1/embeddings`), `CHANGE_ME_STRONG_PASSWORD`.

Память (шаг 7) требует сборки FalkorDB из исходников и venv — но сервис и
дашборд работают и без неё; можно поднимать в два этапа: сначала шаги 4–6,
потом память.

Рабочая директория ассистента (пустая, без проектов и индексов):

```bash
mkdir -p "${WORKSPACE_ROOT:-/root/workspace}" /root/oc-logs /root/oc-memory/logs
```

## Шаг 4. Сервис наружу

Именно **фоновый сервис** OpenCode — правильный сервер стека: он держит
веб-морду и переживает дисконнекты. Отдельный `opencode serve` запускать
не нужно (сервис сам стартует процесс `opencode serve --service`).

```bash
opencode service set hostname 0.0.0.0
opencode service set port 42617
opencode service start
opencode service status   # → http://0.0.0.0:42617
```

Настройки сохраняются в `/root/.config/opencode/service.json` — переживают рестарты.
Супервизор (шаг 5) watchdog'ает именно `opencode service status`.

Публичный адрес:

```bash
sail box address <BOX_ID> 42617
# → https://sb-<id с дефисами вместо подчёркиваний>-42617.sail.box
```

## Шаг 5. Супервизор v3

```bash
chmod +x /root/oc_super.sh
setsid /root/oc_super.sh >/root/oc-logs/super-launch.log 2>&1 </dev/null &
```

Цикл 10 с: redis (ping-гвард) → graphiti-mcp (health-гвард `:8000/health`,
retry не чаще раза в 60 с) → poller (pgrep-гвард) → `oc-task-watch.sh` →
`oc-model-watch.sh` → `opencode service start`, если порт 42617 никем не
слушается (`ss -ltn`). Расписание моделей (если включено) крутится отдельным
процессом (`... # oc-model-schedule-loop`, pgrep по маркеру) — независим от
основного цикла. Личные сервисы владельца добавляются своими `start_*`
функциями перед `while true`.
Логи: `/root/oc-logs/super.log`, `service.log`, `/root/oc-memory/logs/*`.

**После wake бокса из sleep/pause супервизор надо поднимать этой же командой
руками** — фоновые процессы не переживают заморозку. Холодный старт — руками,
cron/systemd на боксе нет.

## Шаг 6. Авторизация

Пароль — боевой режим: `OPENCODE_PASSWORD` в `/root/.config/opencode/oc.env`
(600; сервис читает при старте, после правки — рестарт). Вход в UI — «Use
password»; API принимает только **Basic auth** (user `opencode`).

Проверка:

```bash
curl -o /dev/null -w '%{http_code}\n' https://<dash-url>/        # 200 — SPA отдаётся
curl https://<dash-url>/api/app                                  # 401 — API закрыт без auth
curl -u opencode:<пароль> -o /dev/null -w '%{http_code}\n' https://<dash-url>/api/app   # 200
```

Нюансы:
- Строка «server password …» в логе — пароль **фонового сервиса**
  (`service.json`), не дашборда; в чат не цитировать.
- Пароль дашборда и ключи — не публиковать в чатах и не коммитить.

Пейринг-линки (одноразовые, TTL 5 мин) — альтернатива, в проде не используются:
`opencode pair --url https://<dash-url>` с бокса выдаёт ссылку
`/auth/connect/<code>`; сервер сам ставит cookie (30 дней) и редиректит.
Годится для подключения второго устройства без передачи пароля.

## Шаг 7. Память L1/L2

Самая трудоёмкая часть. Компоненты (всё в `/root/oc-memory/`):

**L1 журнал** (мгновенный, точный):
- `journal/poller.py` тейлит `session_message` из `~/.local/share/opencode/opencode.db`
  (WAL; курсор по rowid, типы user/assistant; текст assistant — из
  `data.content[]`, части `type=="text"`) → SQLite FTS5 `journal/journal.db`.
  Цикл 15 с, batch 500; в FTS **только INSERT** (вставки `'delete'` ломали
  индекс: «database disk image is malformed»).
- MCP `journal` (local stdio, `journal_mcp.py`): `memory_recent(n)`,
  `memory_search(query, limit)`; запрос строится как `"токен"*` — префиксный
  матчинг ловит словоформы.

**L2 Graphiti** (смысловая, долговременная):
- FalkorDB: redis (собран из исходников, `make MALLOC=libc`) с модулем
  `--loadmodule falkordb.so`, `--bind 127.0.0.1`, порт 6379.
- `graphiti-mcp` на `127.0.0.1:8000/mcp/` (код — `assets/memory/graphiti-mcp/`,
  запускается `venv/bin/python main.py` с env из `graphiti.env`).
  Требует python-venv с зависимостями `requirements.txt` (graphiti-core, mcp 2.x).
  Ловушки mcp 2.x: класс `MCPServer` (не `FastMCP`), клиент
  `streamable_http_client`, URL **со слэшем** `/mcp/`. У graphiti-mcp нет
  `/v1/models` (404 — норма).
- LLM — Sail (`MODEL_NAME=zai-org/GLM-5.3-Flash`), эмбеддер — OpenRouter
  qwen3-embedding-8b (4096 dims). Экстракция асинхронная: эпизод → ~7 LLM-вызовов
  → факт в графе (ждать ~60–90 с). `GRAPHITI_GROUP_ID=<GROUP_ID>` — граф бокса
  отдельная группа, с локальной памяти не синхронизируется.

**Автосбор** — плагин `opencode-graphiti-extractor` (`"plugins"` в opencode.json,
пакет `/root/oc-memory/opencode-graphiti-extractor`; параметры: groupId `<GROUP_ID>` (в шаблоне `default`),
`debounceMs: 60000`, `minTurns: 2`). Ключевой нюанс: плагин работает в процессе
**сервиса** — веб-сессии собираются, а CLI `opencode run` флушить не успевает
(процесс умирает до конца debounce; exit-flush в плагине нет). Лог плагина:
`~/.config/opencode/graphiti-extractor.log`. Recall (инъекция памяти в контекст)
выключен — поиск агент делает сам через MCP.

**Вайринг в opencode.json**: MCP `graphiti-memory` (remote `http://127.0.0.1:8000/mcp/`)
+ `journal` (local stdio, venv-питон); instructions `graphiti-memory.md`
(группа `<GROUP_ID>`) + секция «Память» в `assistant.md`.

E2E-проверка: отправить в веб-моде сообщение с маркером (`memsmoke2026xyz`),
через ~2 мин проверить `search_memory_facts` на факт с маркером.

## Шаг 8. sail CLI на боксе

```bash
# бинарь в /root/.sail/bin/sail (инсталлятор Sail), затем шим:
ln -sf /root/.sail/bin/sail /usr/local/bin/sail
# ключ: /root/.config/opencode/sail.env (600), формат SAIL_API_KEY=...
```

- Инсталлятор прописывает `/root/.sail/bin` в `.bashrc`/`.profile` — эти строки
  **закомментировать**, иначе они перекрывают шим и CLI ведёт себя по-разному
  в разных шеллах. Канонический путь — шим в `/usr/local/bin`, ключ читает из
  `sail.env`. Проверять и в login-шелле, и в чистом окружении
  (`env -i PATH=/usr/local/bin:/usr/bin:/bin bash -c 'sail --version'`).
- Через CLI ассистент управляет боксами орги: list/exec/cp/pause/sleep и т.д.
  Экономия: не будить боксы без необходимости.

## Шаг 9. Орг-секреты (egress-инъекция)

Ключей моделей на боксе быть не должно. Org-секреты Sail вставляются
egress-политикой в исходящие HTTPS-заголовки — бокс значений не видит.

Семантика (проверено тестами 31.10):
- Правило **перезаписывает** одноимённый заголовок запроса (bogus → реальное
  значение); проверять bogus-заголовком.
- Для `sailbox-api.sailresearch.com` правила **не применяются** — исключение
  Sail (управление боксами идёт с SAIL_API_KEY из `sail.env`, 600).
- Политика **неизменяема**: изменения = новая политика + `sail box egress-policy set`.

Рецепт добавления секрета: создать политику с правилом «заголовок ← секрет»,
привязать к боксу `sail box egress-policy set`, проверить bogus-заголовком
на целевой домен. Пример правила: хост `api.example.com`, заголовок
`Authorization: Bearer ${secrets.EXAMPLE_API_KEY}`. В политику включай только
те хосты, что реально нужны стеку.

## Шаг 10. Воркспейс: одна папка = один проект

Правило: **каждый проект — отдельная папка в `<WORKSPACE_ROOT>`** (например
`/root/workspace`). Тогда в приложении OpenCode проект открывается своей сессией
со своей историей, а не «в общем корне». Инфраструктура (`/root/oc-*`,
`/root/.config/opencode`, `/root/backups`) — вне воркспейса.

Воркспейс создаётся **пустым**: ни проектов, ни каталога проектов, ни истории
в шаблон не входит. Что владелец положит туда дальше — его дело и его данные.

### Как OpenCode хранит проекты (полезно при эксплуатации своей копии)

БД — `~/.local/share/opencode/opencode.db`: `project` (id = sha1 пути worktree),
`worktree`, `session_v2.directory`; журнал событий `event` пуст, состояние живёт
в таблицах. `sqlite3` CLI на боксе нет — только python3. Отсюда:

- Переместил папку проекта — приложение продолжит открывать его по старому
  пути, пока БД не обновлена. Надёжнее: остановить сервис, бэкап БД, правка,
  старт.
- Рецепт переезда папки `OLD` → `NEW` (все пути — свои):

```bash
mkdir -p ~/backups/opencode
cp ~/.local/share/opencode/opencode.db ~/backups/opencode/opencode.db-$(date +%F)-bak
python3 - <<'EOF'
import sqlite3
db = "/root/.local/share/opencode/opencode.db"
OLD, NEW = "/path/old", "/path/new"
c = sqlite3.connect(db)
c.execute("UPDATE project SET worktree=replace(worktree,?,?) WHERE worktree LIKE ?||'%'", (OLD, NEW, OLD))
c.execute("UPDATE worktree SET directory=replace(directory,?,?) WHERE directory LIKE ?||'%'", (OLD, NEW, OLD))
c.execute("UPDATE session_v2 SET directory=replace(directory,?,?) WHERE directory LIKE ?||'%'", (OLD, NEW, OLD))
c.commit()
print(c.execute("PRAGMA integrity_check").fetchone())
EOF
```

- **id проекта** — хэш старого пути; при переезде остаётся прежним, это норма
  (id — ключ, а не отображение). Нужен «чистый» проект — завести новый (открыть
  папку) и при надобности перенести сессии через `session_move`.
- **Мусорные проекты** (`/`, `/tmp`, `/root` — создаются сами при случайном
  запуске в этих папках) убираются из списка архивированием:
  `UPDATE project SET time_archived = <ms epoch> WHERE worktree IN (...)`.
- Проект, в котором живёт **текущая** сессия, не архивировать — пропадёт сам
  диалог. Правка путей и архивирование не трогают сообщения (`session_message`).

## Развёртывание чистой копии на новом боксе

Сценарий: новый бокс (или тот же после «Чистой переустановки opencode»).
Разворачивается только инфраструктура из `assets/`; **данные не переносятся** —
новая копия стартует с пустой историей, пустым воркспейсом и пустой памятью.

### Что берётся из assets/

| Из `assets/` | Создаётся заново на месте |
|---|---|
| `opencode.json`, `agents/*.md`, `graphiti-memory.md`, `oc.env.example` | бинарь OpenCode (инсталлятор v2), symlink в `/usr/local/bin` |
| `oc_super.sh`, `oc-task-watch.sh`, `oc-model-schedule.sh`, `oc-profile.sh` | venv python + `requirements.txt` graphiti-mcp |
| `memory/` (poller, journal_mcp, graphiti-mcp, extractor) | FalkorDB и redis (сборка из исходников) |
| `memory/graphiti.env.example` → свой env | `service.json` (`opencode service set hostname/port`) |
| — | ключи: `sail.env`, `graphiti.env`, apiKey в конфиге |

### Что не переносится никогда

- воркспейс и проекты (`<WORKSPACE_ROOT>`) — только `mkdir` пустой папки;
- история диалогов `opencode.db`, журнал `journal.db`, граф Graphiti;
- каталог скиллов `<SKILLS_ROOT>` (это наработки владельца; ставь свой набор);
- `profiles/` с чужими профилями, `~/.config/opencode/skills|agents` сверх
  шаблона, любые файлы с ID/доменами/секретами предыдущего владельца.

### Порядок

1. `sail box create` → применить свою egress-политику
   (`sail box egress-policy set`) — тогда секреты вообще не нужно переносить.
2. OpenCode v2 (`https://opencode.ai/v2/install`), symlink, `--version`.
3. Залить `assets/` по таблице шага 3 и подставить **свои** значения
   плейсхолдеров: `<SAILBOX_ID>` (в `oc-task-watch.sh`), `<ASSISTANT_NAME>`,
   `<WORKSPACE_ROOT>`, `<GROUP_ID>`, `<EGRESS_POLICY_ID>` (в `assistant.md`),
   `PASTE_SAIL_API_KEY`, `PASTE_OPENROUTER_KEY`, `CHANGE_ME_STRONG_PASSWORD`.
4. `mkdir` пустых каталогов: `<WORKSPACE_ROOT>`, `/root/oc-logs`,
   `/root/oc-memory/logs`.
5. `opencode service set hostname 0.0.0.0` + `port 42617` → `service start` →
   `sail box address <BOX_ID> 42617`.
6. `chmod +x` всем `oc-*.sh`, `oc_super.sh`; `setsid /root/oc_super.sh …` —
   супервизор поднимет redis/graphiti/poller по мере готовности.
7. Память (шаг 7) — в два этапа: сначала сервис и морда, потом FalkorDB+Graphiti.
   Граф стартует пустым.
8. Прогнать чек-лист (ниже) и аудит на остатки плейсхолдеров.

### Грабли переноса/развёртывания

- Забытый `chmod +x` — супервизор молча не поднимается (грабля №6).
- Незаменённый `<SAILBOX_ID>` в `oc-task-watch.sh` — авто-слип будет дёргать
  чужой бокс. Проверять `grep -rn '<SAILBOX_ID>\|PASTE_' /root`.
- Незаменённые `<ASSISTANT_NAME>` / `<WORKSPACE_ROOT>` / `<GROUP_ID>` —
  агент будет ссылаться на несуществующие пути и чужую группу памяти.
- Копирование `profiles/` с чужими профилями: `profiles/active` указывает на
  профиль, которого нет — конфиг остаётся рабочим, но `oc-profile.sh` ругается;
  сбросить `default` или удалить `active`.

## Эксплуатация

Логи: `/root/oc-logs/` (super.log, service.log), `~/.local/share/opencode/`,
`/root/oc-memory/logs/`.

**Рестарт супервизора/сервиса** (сессии и логин переживают):

```bash
pkill -f '[o]c_super.sh'; pkill -f '[o]pencode serve'
setsid /root/oc_super.sh >/root/oc-logs/super-launch.log 2>&1 </dev/null &
```

Квадратные скобки обязательны: `pkill -f oc_super.sh` матчит и **свою же**
командную строку (`bash -lc '... oc_super.sh ...'`) — убивает вызывающий шелл
вместе с exec-сессией. Альтернатива: запускать из отдельного процесса/по PID.

**Перед рестартом — проверить тишину** (нет живого turn'а, иначе ответ
пользователя пропадёт): SQLite `~/.local/share/opencode/opencode.db`, таблица
`session_message` (колонки `time_created`, `time_updated`, `data`, ms epoch) —
последнее сообщение должно быть `type=idle` и не свежим. sqlite3 CLI на боксе
нет — python3.

**Очистка диалогов** (полный сброс истории): остановить сервис, удалить
`~/.local/share/opencode/opencode.db*` (+ при желании бэкап), запустить снова.

`~/.local/share/opencode` чистить полезно регулярно: db тестовых сессий
растёт (~36 МБ за день тестов), диск бокса списывается в деньги.

**Расписание моделей** (опционально; `/root/oc-model-schedule.sh`, лог
`/root/oc-logs/model-sched.log`): раз в 60 с сверяет `model` в `opencode.json`
с текущим окном — `PEAK_MODEL` внутри `PEAK_WINDOWS` (UTC, пн–пт), иначе
`OFFPEAK_MODEL`. Модели и окна задаются в начале скрипта (переменные окружения
или правка шапки). Идемпотентно: файл переписывается только при смене модели.
Работает отдельным циклом (`pgrep -f oc-model-schedule-loop`), поэтому переживает
падения основного лупа. Хочешь закрепить модель вручную — останови этот цикл,
иначе расписание вернёт своё. Не нужен — не запускай (шаблон работает без него).

**Профили конфигурации** (опционально): `/root/oc-profile.sh status|<имя>` —
копирует `opencode.json`, `agents/*.md` и (если есть) `oc-model-schedule.sh` из
`/root/.config/opencode/profiles/<имя>/`, пишет `profiles/active`, сбрасывает
троттлинг расписания. Набор профилей создаёт владелец, в шаблоне их нет. После
переключения сервис нужно рестартовать (конфиг не hot-reload'ится).

**Авто-слип по задачам** (`/root/oc-task-watch.sh`, лог
`/root/oc-logs/taskwatch.log`): держит `auto_sleep` бокса выключенным, пока
есть активность — свежие записи в `session_message` (моложе 10 мин),
открытые соединения на `:42617`, заметный CPU/loadavg. Полный простой N циклов →
включает авто-слип (60 с) и, при закрытом дашборде, отправляет `POST /sleep`.
Ошибка чтения БД трактуется как «занят» (fail-safe). Если бокс неожиданно
засыпает посреди работы — смотреть этот лог и `SB_ID` в скрипте.

## Оркестрация

Пайплайн: **ассистент** (диалог, делегация через task-тулс) → **архитектор**
(subagent, independent; декомпозиция + `SPEC.md` до кода, спавн воркеров,
независимая приёмка) → **воркеры** (built-in general subagent или CLI) →
**QA** (subagent, GLM-5.3-Flash effort high; ревью/фикс/доки/тесты).

Промпты ролей — `assets/agents/{assistant,architect,coder,qa}.md` (эталонные копии;
живые — в `/root/.config/opencode/agents/*.md`; после правки живых синхронизируй
сюда, для применения нужен рестарт сервиса).

### Конвенция документации проекта

| Файл | Создаёт | Поддерживает | Содержимое |
|---|---|---|---|
| `README.md` | архитектор (каркас) | QA (синхронно с кодом) | для людей: что за продукт, запуск в одну команду |
| `SPEC.md` | архитектор | — | текущая задача: план, тикеты T1..Tn, критерии приёмки |
| `AGENTS.md` | архитектор (каркас) | QA после каждой задачи | стабильные факты: стек, структура, команды, деплой, URL, инварианты, грабли; < 150 строк, индексный |
| `DOCS.md` | QA | QA | ход задачи: что изменилось, как проверено, риски |

- OpenCode подхватывает `AGENTS.md` автоматически — воркер с холодного старта
  получает карту проекта до первого промпта.
- Один факт — в одном месте: команды запуска/структура — только в `AGENTS.md`,
  не дублировать в DOCS и README.
- Приоритет источников для воркера: конкретная задача — `SPEC.md`;
  окружение/структура — `AGENTS.md`; противоречие — в отчёт, не молча.

Требования к промптам воркеров (выстраданное):

- **Явный `-m <модель>`** в каждом `opencode run` — иначе дефолт не той модели.
- **Отдельные shell-вызовы на каждую команду** (`separate shell calls, not
  compound`) — составные команды (`cd && ...`, пайпы) режутся shell-политикой.
- **`If a shell call needs approval, pass approved=true`** — агент умеет сам,
  напоминание экономит итерации.
- Идемпотентность: `rm -f` ожидаемых артефактов первым шагом теста.

Шаблон делегации воркера (даётся архитектору):

```text
Spawn TWO independent opencode workers in this directory using shell
commands (separate shell calls, not compound):
opencode run -m sail/deepseek-v4.1-flash-1017-balanced <worker instruction>.
If a shell call needs approval, pass approved=true.
```

Шаблон QA-промпта (EN, даётся QA-агенту): сгруппировать изменения по
компонентам; для каждого — сравнить с SPEC/требованием, найти несоответствия,
проверить запуском/тестами; исправить найденное; обновить документацию по
матрице (DOCS.md — ход задачи; AGENTS.md — стабильные факты; README — для
людей; см. «Конвенция документации проекта» выше); финальный вердикт с явным
OK/FAIL и списком файлов + отдельной строкой статус документации. Структура
ответа: `## Changes` / `## Verification` / `## Issues Found & Fixes` /
`## Documentation` / `## Verdict`. Референс — `assets/agents/qa.md`.

## Чистая переустановка opencode

Раскладка на диске:

| Путь | Что | Можно ли сносить |
|---|---|---|
| `/root/.opencode/bin/opencode` | бинарь (~250 МБ) | да, восстановится инсталлятором |
| `/root/.config/opencode/opencode.json` | конфиг (**секрет!** apiKey inline) | нет — сначала вынуть ключ |
| `/root/.local/share/opencode/` | opencode.db + WAL + логи | да, создаётся заново |
| `/root/.cache/opencode/` | кэш | да |
| `/usr/local/bin/opencode` | symlink | да, пересоздать `ln -sf` |

Рецепт (проверен):

```bash
# 1. стоп (сервис стартует по требованию, но может висеть)
pkill -f '/root/.opencode/bin/opencode' || true

# 2. вынуть apiKey из старого конфига (НЕ печатать в лог!)
KEY=$(python3 -c "import json;print(json.load(open('/root/.config/opencode/opencode.json'))['providers']['sail']['settings']['apiKey'])")

# 3. снести следы
rm -rf /root/.opencode /root/.config/opencode /root/.local/share/opencode /root/.cache/opencode

# 4. поставить v2
curl -fsSL https://opencode.ai/v2/install | bash

# 5. вернуть конфиг (assets/opencode.json с $KEY), затем:
chmod 600 /root/.config/opencode/opencode.json
ln -sf /root/.opencode/bin/opencode /usr/local/bin/opencode

# 6. верификация реальным запросом
opencode run -m sail/glm-5.3-flash-balanced 'Reply with exactly: STACK-OK'
```

Перед сносом — проверить тишину (см. «Эксплуатация»). Нюансы конфига:
`modelID` — вербатим id из `GET /v1/models` шлюза; алиас слева — то, что после
`sail/` в `-m`; DeepSeek на Sail **text only** (не добавлять `image` в
`capabilities.input`); `store: true` в provider `body` нужен.

## Деньги

- Бокс: ~$0.011/ч при 24/7 (~$8/мес); RAM учитывается с page cache.
  Неактивный бокс — `pause`/`sleep` (скилл `sailboxes`).
- Токены (порядок величин): прямой запрос архитектора ~$0.0005–0.0014;
  полный пайплайн с 2 воркерами ~$0.01; QA-смок ~9k токенов — центы.
  Расход воркеров — в их собственном аккаунте opencode.

## Каталог проблем (реальные грабли стека)

| # | Проблема | Симптом | Причина / фикс |
|---|---|---|---|
| 1 | Инсталлятор поставил не ту версию | `opencode.ai/install` → v1.x | v1-инсталлятор принципиально не ставит 2.x. Только `https://opencode.ai/v2/install` |
| 2 | opencode не видит новый конфиг | старая модель/ошибка схемы | Конфиг читается при старте сервиса. После правки: рестарт сервиса |
| 3 | Морда берёт дефолтную модель не из конфига | UI показывает `opencode/flint-40b-free` | Морда игнорирует верхнеуровневый дефолт. Фикс: policies `provider.use` deny `*` + allow `sail` (+ `"model"` в конфиге) — пикер показывает только sail-модели |
| 4 | Shell-политика режет составную команду | `cd && ...`, пайпы отклоняются | Составное = medium-risk → нужен `approved=true`. Воркерам — отдельные вызовы на каждую команду |
| 5 | Кавычки/`$`/кириллица ломаются в exec | кривой скрипт на боксе | Скрипты — ASCII-only, заливать `sail box cp` (`--user 0:0` вверх, без флага вниз); кириллица в exec-скриптах портится молча (PowerShell 5.1 → CP1251) |
| 6 | Залитый `sail box cp` скрипт не стартует | супервизор молча не поднялся | `cp` не переносит exec-бит → `chmod +x` после каждой заливки. Первый прогон — с видимым stderr (не прятать в `/dev/null`) |
| 7 | «listener not found» от Sail edge | 404 на публичный URL при живом сервисе | Опечатка в хосте: `sb-<id>-<port>.sail.box`, подчёркивания box id → дефисы. `sail box address` идемпотентен — перерегистрировать |
| 8 | Авторизация встроенной морды | «как логиниться?» | `OPENCODE_PASSWORD` в `/root/.config/opencode/oc.env` (600). API — только Basic auth (user `opencode`). «server password» в логе — пароль сервиса, не дашборда |
| 9 | Рестарт уронил чужой turn | пользователь в веб-моде ждал ответ | Проверять тишину по `session_message` (см. «Эксплуатация») перед рестартом |
| 10 | `sail` на боксе ведёт себя по-разному | CLI то с ключом, то без | rc-строки инсталлятора перекрывают шим — закомментировать; проверять login-шелл и `env -i` |
| 11 | Плагин памяти не собирает CLI-сессии | `opencode run` не флушит | Плагин живёт в процессе сервиса; CLI-процесс умирает до конца debounce. Тестировать через веб-морду |
| 12 | FTS-индекс «malformed» | ошибка БД журнала | В FTS — только INSERT; `'delete'`-вставки ломали индекс |
| 13 | Эмбеддер не на Sail | 404 на `/v1/embeddings` | У Sail нет embeddings — эмбеддер OpenRouter (qwen3-embedding-8b) в `graphiti.env` |
| 14 | MCP-клиент graphiti не коннектится | ошибки импорта/подключения | mcp 2.x: класс `MCPServer`, клиент `streamable_http_client`, URL со слэшем `/mcp/` |
| 15 | Чтение больших файлов ридером скачет | offset игнорируется | PowerShell: `(Get-Content $f \| Select-Object -Skip N -First M)` |
| 16 | SQLite живого сервиса читается с ошибкой | WAL-лок | python3 + sqlite3 `file:...?mode=ro`; sqlite3 CLI на боксе нет |
| 17 | Прокси-сервисы умирают молча | дашборд недоступен | Все долгоживущие процессы — watch-циклами под супервизором |
| 18 | Проверить промпт агента E2E без боя | — | `opencode run -m sail/glm-5.3-flash-balanced "<контрольный вопрос>"` — тот же primary-агент. `opencode service status` для диагностики бесполезен (печатает только URL) |
| 19 | Проект открывается по старому пути после переноса папки | в списке проектов два пути, сессии «не там» | Путь зашит в `opencode.db` (`project.worktree`, `worktree.directory`, `session_v2.directory`). Бэкап → UPDATE → `PRAGMA integrity_check` (шаг 10) |
| 20 | Список проектов засорён (`/`, `/tmp`, `/root`) | десятки пустых проектов | Сами создаются при случайном запуске в этих папках. `time_archived = ms epoch` скрывает их, данные не трогаются. Текущий проект (`/root/.config/opencode`) не архивировать |
| 21 | Рестарт супервизора убил собственную exec-сессию | команда оборвалась без вывода | `pkill -f oc_super.sh` матчит свою же командную строку. Писать `pkill -f '[o]c_super.sh'` |
| 22 | Модель «сама» вернулась к прежней | ручная правка `model` откатилась через минуту | `oc-model-schedule.sh` переписывает `model` по расписанию. Остановить цикл `oc-model-schedule-loop` или выставить нужную модель в профиле |
| 23 | Авто-слип уложил чужой/свой бокс | бокс спит посреди работы | `oc-task-watch.sh` с чужим `SB_ID` (после переноса) или fail-safe сработал иначе; смотреть `taskwatch.log` |

Проблемы прежних архитектур (delegate-схема, config.toml, WS `/ws/chat`,
costs.jsonl, IDENTITY-бандлы, PWA-прокси) в актуальную версию не входят — они
относились к снятому с эксплуатации стеку и выпилены вместе с ним.

## Чек-лист после деплоя

1. `opencode --version` → v2.x.
2. `opencode service status` → URL; `sail box address` → публичный URL.
3. Вход в UI по паролю; без auth `/api/app` отдаёт 401.
4. Пикер моделей — только sail-модели; дефолт — `sail/glm-5.3-flash-balanced`.
5. `opencode run -m sail/glm-5.3-flash-balanced 'Reply with exactly: STACK-OK'` → STACK-OK.
6. Супервизор жив: `pgrep -f '[o]c_super.sh'`; super.log растёт; все `oc-*.sh` с `chmod +x`.
7. Память: redis PONG на 6379, `:8000/health` → healthy, poller в pgrep;
   маркер через веб-морду дошёл до факта в графе.
8. sail CLI: `sail box list` на боксе работает (шим + sail.env).
9. Egress: bogus-заголовок на целевом домене возвращает реальное значение.
10. Плейсхолдеров не осталось:
    `grep -rn '<SAILBOX_ID>\|<ASSISTANT_NAME>\|<WORKSPACE_ROOT>\|<GROUP_ID>\|<EGRESS_POLICY_ID>\|PASTE_' /root/.config/opencode /root/oc-memory /root/oc-*.sh`;
    `SB_ID` в `oc-task-watch.sh` — свой; `oc-profile.sh status` — ожидаемый профиль
    (или профилей нет вовсе).
11. Аудит чистоты перед передачей копии (если скилл/бокс кому-то отдаётся):
    `grep -rniE 'sb_[0-9a-f]{8}|ep_[0-9a-f]{8}|Bearer [A-Za-z0-9_-]{20,}|PASTE_|CHANGE_ME_' <SKILLS_ROOT>/<скилл>`
    → пусто; воркспейс и история БД в копию не входят.
12. Воркспейс: `<WORKSPACE_ROOT>` существует и пуст (или содержит только то,
    что владелец создал сам).
