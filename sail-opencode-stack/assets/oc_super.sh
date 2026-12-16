#!/bin/bash
# Supervisor v3: web dashboard service + memory stack
# (falkordb on 6379, graphiti-mcp on 8000, journal poller) + /tmp self-clean.
# Личные сервисы владельца (релеи, боты, воркеры публикаций) сюда не входят:
# добавляй их отдельными start_* функциями в своей копии.
mkdir -p /root/oc-logs /root/oc-memory/logs

MEM=/root/oc-memory
GRAPHITI_LAST_TRY=0

# Self-cleaning /tmp: hourly, remove non-socket entries older than 48h.
( while true; do
    find /tmp -mindepth 1 -maxdepth 1 ! -type s ! -type p -mtime +2 -exec rm -rf {} + 2>/dev/null >/dev/null
    sleep 3600
  done ) >/dev/null 2>&1 &

start_redis() {
  if ! "$MEM/redis/bin/redis-cli" -p 6379 ping 2>/dev/null | grep -q PONG; then
    "$MEM/redis/bin/redis-server" --port 6379 --bind 127.0.0.1 \
      --loadmodule "$MEM/falkordb/falkordb.so" --daemonize yes --save '' --appendonly no \
      --dir "$MEM/falkordb" --logfile "$MEM/logs/falkordb.log"
    echo "$(date -u) redis (re)started" >> /root/oc-logs/super.log
  fi
}

start_graphiti() {
  local now
  now=$(date +%s)
  if [ $((now - GRAPHITI_LAST_TRY)) -lt 60 ]; then return; fi
  GRAPHITI_LAST_TRY=$now
  if ! curl -s -m 3 http://127.0.0.1:8000/health 2>/dev/null | grep -q healthy; then
    ( set -a; . "$MEM/graphiti.env"; set +a
      cd "$MEM"
      nohup "$MEM/venv/bin/python" "$MEM/graphiti-mcp/main.py" >> "$MEM/logs/graphiti.log" 2>&1 &
    )
    echo "$(date -u) graphiti (re)started" >> /root/oc-logs/super.log
  fi
}

start_poller() {
  if ! pgrep -f "journal/poller.py" >/dev/null 2>&1; then
    nohup "$MEM/venv/bin/python" "$MEM/journal/poller.py" >> "$MEM/logs/journal-poller.out" 2>&1 &
    echo "$(date -u) poller (re)started" >> /root/oc-logs/super.log
  fi
}

start_taskwatch() {
  if ! pgrep -f "oc-task-watch.sh" >/dev/null 2>&1; then
    nohup bash /root/oc-task-watch.sh >/dev/null 2>&1 &
    echo "$(date -u) taskwatch (re)started" >> /root/oc-logs/super.log
  fi
}

start_modelwatch() {
  if ! pgrep -f "oc-model-watch.sh" >/dev/null 2>&1; then
    chmod +x /root/oc-model-watch.sh
    nohup bash /root/oc-model-watch.sh >/dev/null 2>&1 &
    echo "$(date -u) model-watch (re)started" >> /root/oc-logs/super.log
  fi
}

start_modelsched() {
  # Постоянный цикл расписания — независимый процесс, переживает баги основного лупа.
  if ! pgrep -f "oc-model-schedule-loop" >/dev/null 2>&1; then
    nohup bash -c 'while true; do bash /root/oc-model-schedule.sh; sleep 60; done # oc-model-schedule-loop' \
      >/dev/null 2>&1 &
    disown 2>/dev/null
    echo "$(date -u) model-sched loop (re)started" >> /root/oc-logs/super.log
  fi
}

while true; do
  start_redis
  start_graphiti
  start_poller
  start_taskwatch
  start_modelwatch
  if ! /usr/bin/ss -ltn | /usr/bin/grep -q ":42617"; then
    ( cd /root && opencode service start >>/root/oc-logs/service.log 2>&1 )
    echo "$(date -u) service (re)started" >> /root/oc-logs/super.log
  fi
  sleep 10
done