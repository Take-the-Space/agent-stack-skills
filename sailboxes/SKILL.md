---
name: sailboxes
scope: infra
description: Operate Sail Sailboxes (persistent Linux VMs billed by observed usage) through the HTTPS API — statuses, pause/sleep/resume/terminate, exec, auto-sleep, and spend checks, plus the rules that keep idle boxes at $0. Use when the user mentions a Sailbox, asks to start/stop/keep a box alive cheaply, asks what a box costs, or when working in projects that run on Sailboxes.
---


# Sailboxes: эксплуатация и деньги

Sailbox — полноценная Linux-VM с посекундной оплатой. Платим **только за факт `running`**, причём за фактическое потребление (vCPU/RAM/диск), а не за размер. `sleeping`, `paused`, `checkpointing`, `cold-starting` — $0.

Управление идёт через HTTP API `https://sailbox-api.sailresearch.com/v1`. Ключ на этой машине лежит в `~/.config/opencode/opencode.json` → `providers.sail.settings.apiKey` (в шелле `SAIL_API_KEY` обычно не выставлен — не рассчитывай на него).

## Железные правила

1. **Никогда не оставлять бокс `running` без активной задачи.** «Пусть работает на всякий случай» — это счёт. Хранение = `pause` / `sleep`.
2. **По умолчанию `pause`, а не `sleep`.** `pause` будится только явным `resume`. `sleep` просыпается от любого трафика на опубликованный порт, крона, `wake_at` и `exec` — посторонний сканер или health-check соседа снимет его с бесплатного состояния. `sleep` — только если бокс *должен* сам подниматься по трафику.
3. **`max_lifetime_seconds` на долгоживущие боксы не ставить.** Он терминирует и спящие — «бесплатное хранение» кончится удалением.
4. **Volumes капают всегда**, даже когда все боксы спят. Не заводить без нужды, удалять после использования.
5. **Не отвечать про статус и расход по памяти** — проверять `-Action list` / `-Action spend`.
6. **Любой resume может быть холодным** (после upgrade — всегда). Код и коннектор должны переживать старт с чистого диска.

## Статусы

| Статус | Платно | Чем будится |
| - | - | - |
| `running` | да, посекундно | — |
| `sleeping` | нет | ingress-трафик, cron, `wake_at`, `exec`, `resume` |
| `paused` | нет | только `resume` |
| `checkpointing` / `cold-starting` / `resuming` | нет | — (переходные) |
| `failed` | нет | `resume` может не сработать — читать `error_message` |
| `terminated` | нет | ничем, необратимо |

`terminated` боксы остаются в `list` — фильтруй по `status`.

## Деньги

Ставки (за час):

| Ресурс | Цена |
| - | - |
| Использованный vCPU | $0.015 |
| Использованная RAM, GiB (включая page cache гостя) | $0.008 |
| Использованный NVMe, GiB | $0.0007 |
| Volume, GiB (круглосуточно) | $0.000411 |

Плата за создание только на Free: `s` $0.005, `m` $0.01, `l` $0.012 (на Pro/Enterprise — $0). `resize` её не берёт.

Размеры — **потолки, не резервации**:

| Size | vCPU | RAM ceiling | Disk ceiling |
| - | - | - | - |
| `s` | 1 | 16 GiB (до 64) | 32 GiB (до 128) |
| `m` (default) | 4 | 32 GiB (до 128) | 128 GiB (до 512) |
| `l` | 8 | 64 GiB (до 256) | 256 GiB (до 1 TiB) |

Прикидка: бокс, который реально держит 0.2 vCPU, 3 GiB RAM и 20 GiB диска, стоит `0.2*0.015 + 3*0.008 + 20*0.0007 = $0.041/ч`, то есть ~$1/сутки и ~$30/мес, если не спать. Отсюда правило: закончил работу — `pause`.

Volume 10 GiB = `10*0.000411*730 ≈ $3/мес` независимо от состояния боксов.

## Хелпер

`~/.config/opencode/skills/sailboxes/sailbox.ps1` — читает ключ из конфига, ничего не требует в окружении.

```powershell
$S = "$env:USERPROFILE\.config\opencode\skills\sailboxes\sailbox.ps1"
& $S -Action list                     # все боксы + live-флаг
& $S -Action get    -Id sb_xxx
& $S -Action pause  -Id sb_xxx
& $S -Action resume -Id sb_xxx
& $S -Action exec   -Id sb_xxx -Command "uname -a"
& $S -Action spend                    # расход с начала месяца
& $S -Action spend  -Days 7
& $S -Action wake   -Id sb_xxx -Minutes 60
& $S -Action autosleep -Id sb_xxx -Minutes 300      # автосон через 5 минут простоя
& $S -Action autosleep -Id sb_xxx -Off
& $S -Action terminate -Id sb_xxx     # необратимо, спросить пользователя
```

`-Id` принимает и `sb_...`, и имя бокса (`<box-name>`) — имя резолвится через `list`, при неоднозначности скрипт попросит id.

Сырой вызов, если хелпера нет:

```powershell
$key = (Get-Content "$env:USERPROFILE\.config\opencode\opencode.json" -Raw | ConvertFrom-Json).providers.sail.settings.apiKey
Invoke-RestMethod "https://sailbox-api.sailresearch.com/v1/sailboxes?limit=50" -Headers @{ Authorization = "Bearer $key" }
```

`POST /sailboxes/{id}/pause|sleep|resume|terminate|reboot|upgrade|wake_at|auto_sleep`, `POST /sailboxes/{id}/exec` (JSONL, вывод в base64), `GET /sailboxes/spend` (в нанодолларах, `from`/`to` с точностью до минуты).

## После каждой операции

- **resume** → `resume_state`: `running` / `already_running` — готов; `terminal_unavailable` — уже не поднять, смотреть `error_message`. HTTP 200 сам по себе ничего не значит.
- **pause / sleep** → опросить `get`, пока статус не станет `paused` / `sleeping`. Только тогда бокс бесплатный.
- **terminate** → подтвердить у пользователя; отката нет.
- **create** → блокирующий, несколько минут.

## Ловушки

- **Ingress будит `sleep`.** Есть опубликованный порт — бокс не будет лежать бесплатно. Нужен полный покой: `pause` (или снять порт).
- **RAM считается физическая, включая page cache.** Забил кэш чтением файлов — платишь за него, пока ядро его не отдаст.
- **`exec`/`wait` будят спящий бокс.** Проверка «а жив ли» через exec стоит денег. Использовать `get` — он бесплатный.
- **`wake_at`**: более раннее время заменяет прежнее, более позднее — игнорируется. Читать `wake_at` в ответе.
- **Кончились кредиты** → Sail сам ставит running/sleeping боксы на паузу, ничего не удаляет; создание/resume/exec блокируются (402 `credits_exhausted`).
- **Upgrade → холодный resume.** После `upgrade` рассчитывай на старт с пустым RAM.
- **Спящие боксы занимают concurrency-лимит**, даже когда бесплатны.

## Источники

`docs.sailresearch.com`: `sailboxes-lifecycle.md`, `sailboxes-pricing.md`, `sailboxes-billing.md`, `sailboxes-autosleep.md`, `sailboxes-http-api.md`, `api-reference/lifecycle/*`.
