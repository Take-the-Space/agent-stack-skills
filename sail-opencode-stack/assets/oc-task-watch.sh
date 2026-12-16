#!/bin/bash
# oc-task-watch v4: автослип бокса должен срабатывать только когда нет активных задач.
# Сигналы «занят» (ЛЮБОЙ из них -> не спать):
#   1. CPU busy (сборки, тесты, индексы — как раньше)
#   2. НЕТ: высокая загрузка CPU нужна стримам LLM и сетевым вызовам, поэтому
#      главный сигнал — свежая активность сессий в opencode.db:
#      max(time_updated) session_message моложе DB_BUSY_SEC -> busy.
#      Проверка в WAL-режиме, дешёвая; при ошибке чтения -> fail-safe «занят».
#   3. Открытые соединения к дашборду (42617) -> точно не спим.
# Уход в сон: idle N циклов + нет дашборда. «План Б» (POST /sleep при закрытом
# дашборде) разрешён только при полном простое (CPU idle И нет свежей активности).
# После пробуждения бокса (цикл занял >> INTERVAL) — сброс счётчиков и пауза на
# решения, чтобы не уложить только что разбуженный бокс по stale-состоянию.

SB_ID=${SB_ID:-<SAILBOX_ID>}
KEYFILE=${KEYFILE:-/root/.config/opencode/opencode.json}
LOG=/root/oc-logs/taskwatch.log
INTERVAL=15
IDLE_N=3                   # опросов простоя до возврата autosleep
CPU_PCT=10                 # порог мгновенной загрузки CPU, %
LOAD1=0.4                  # порог loadavg 1min
MAX_AWAKE_SEC=$((8*3600))  # страховка: максимум непрерывного OFF
DB_PATH=/root/.local/share/opencode/opencode.db
DB_BUSY_SEC=600            # активность в сессиях моложе этого = busy (стрим LLM, сетевые ожидания)

mkdir -p /root/oc-logs
KEY=$(python3 -c "import json;print(json.load(open('$KEYFILE'))['providers']['sail']['settings']['apiKey'])" 2>/dev/null)
[ -z "$KEY" ] && { echo "no api key" >> "$LOG"; exit 1; }

BASE="https://sailbox-api.sailresearch.com/v1/sailboxes/$SB_ID"
api_sleep() { curl -s -m 10 -X POST "$BASE/auto_sleep" \
  -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" -d "$1"; }
log() { echo "$(date -u '+%Y-%m-%dT%H:%M:%SZ') $*" >> "$LOG"; }

# текущее состояние autosleep с платформы
CUR=$(curl -s -m 10 "$BASE" -H "Authorization: Bearer $KEY" | \
  python3 -c "import json,sys;print(str(json.load(sys.stdin).get('auto_sleep',{}).get('automatic',False)).lower())" 2>/dev/null)
if [ "$CUR" = "true" ]; then autosleep_on=true; else autosleep_on=false; fi
log "watch v4 started, autosleep_on=$autosleep_on"

db_busy() {
  python3 - "$DB_PATH" "$DB_BUSY_SEC" <<'PYEOF' 2>/dev/null
import sqlite3, sys, time
try:
    con = sqlite3.connect(sys.argv[1], timeout=2)
    mx = con.execute("SELECT max(time_updated) FROM session_message").fetchone()[0]
    sys.exit(0 if mx and (time.time() - mx/1000) < float(sys.argv[2]) else 1)
except Exception:
    sys.exit(3)  # ошибка чтения -> fail-safe
PYEOF
}

cpu_busy() {
  local t1 i1 t2 i2
  read -r _ t1 i1 < <(awk '/^cpu /{print $1, $2+$3+$4+$7+$8, $5+$6}' /proc/stat)
  sleep 3
  read -r _ t2 i2 < <(awk '/^cpu /{print $1, $2+$3+$4+$7+$8, $5+$6}' /proc/stat)
  local dt=$((t2-t1)) di=$((i2-i1))
  local tot=$((dt+di))
  [ "$tot" -le 0 ] && return 1
  [ $(( dt*100/tot )) -ge "$CPU_PCT" ] && return 0
  awk -v l="$LOAD1" 'BEGIN{exit !($1>l)}' /proc/loadavg
}

idle_streak=0
gone_streak=0
off_since=$(date +%s)
while true; do
  t0=$(date +%s)

  cons=$(ss -tnH state established '( sport = :42617 )' 2>/dev/null | wc -l)
  if [ "$cons" -gt 0 ]; then
    gone_streak=0
  else
    gone_streak=$((gone_streak+1))   # фикс v4.1: без инкремента план Б был мёртвым кодом
  fi

  cbusy=false; [ "$cons" -gt 0 ] && cbusy=true   # дашборд открыт -> busy
  if cpu_busy; then cbusy=true; idle_streak=0; gone_streak=0; else idle_streak=$((idle_streak+1)); fi
  dbstat=0; db_busy; dbstat=$?
  if [ "$dbstat" -eq 0 ]; then                   # свежая активность сессий -> busy
    cbusy=true; idle_streak=0; gone_streak=0
  elif [ "$dbstat" -eq 3 ]; then                 # не смогли прочитать БД -> fail-safe
    cbusy=true
  fi

  if $cbusy; then
    idle_streak=0
    if $autosleep_on; then
      api_sleep '{"automatic":false}' >/dev/null && {
        autosleep_on=false; off_since=$(date +%s)
        log "busy -> autosleep OFF (cons=$cons)"
      }
    fi
  fi

  # План Б: дашборд закрыт и ПОЛНЫЙ простой (CPU idle И нет активности сессий)
  if [ "$gone_streak" -ge 2 ] && ! $cbusy && [ "$idle_streak" -ge "$IDLE_N" ]; then
    curl -s -m 10 -X POST "$BASE/sleep" -H "Authorization: Bearer $KEY" >/dev/null
    log "no dashboard conns + full idle -> POST /sleep (cons=$cons)"
  fi

  if ! $autosleep_on; then
    awake_sec=$(( $(date +%s) - off_since ))
    idle_done=false; [ "$idle_streak" -ge "$IDLE_N" ] && idle_done=true
    if $idle_done || [ "$awake_sec" -ge "$MAX_AWAKE_SEC" ]; then
      api_sleep '{"automatic":true,"min_seconds_before_sleep":60}' >/dev/null && {
        autosleep_on=true
        if $idle_done; then log "autosleep ON (60s): idle ${IDLE_N}x${INTERVAL}s"
        else log "autosleep ON (60s): max-awake cap ${MAX_AWAKE_SEC}s hit"; fi
      }
    fi
  fi

  sleep "$INTERVAL"

  # Если цикл занял сильно больше INTERVAL — бокс спал (вышли из sleep).
  # Сбрасываем счётчики: stale gone_streak не должен укладывать свежеразбуженный бокс.
  dt=$(( $(date +%s) - t0 - INTERVAL ))
  if [ "$dt" -gt 60 ]; then
    idle_streak=0; gone_streak=0
    log "detected wake-up (cycle ${dt}s over budget), streaks reset"
  fi
done
