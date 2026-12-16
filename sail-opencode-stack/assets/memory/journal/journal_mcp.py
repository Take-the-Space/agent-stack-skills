#!/usr/bin/env python3
"""Journal MCP server (L1 fast memory): stdio MCP exposing instant recall
over the SQLite FTS5 journal filled by poller.py. No LLM, zero cost."""
import json
import sqlite3
from datetime import datetime, timezone

from mcp.server.mcpserver import MCPServer

DB = "/root/oc-memory/journal/journal.db"
FTS_QUERY_LIMIT = 50

mcp = MCPServer("journal")


def conn() -> sqlite3.Connection:
    db = sqlite3.connect(f"file:{DB}?mode=ro", uri=True, timeout=5)
    db.execute("PRAGMA busy_timeout=3000")
    return db


def fmt_ts(ts: int) -> str:
    return datetime.fromtimestamp(ts, tz=timezone.utc).strftime("%Y-%m-%d %H:%M UTC")


def fts_query(query: str) -> str:
    tokens = [t.replace('"', "").replace("*", "") for t in query.split() if t.strip()]
    if not tokens:
        return ""
    # prefix matching: "tok"* — catches word forms (мультиплеер -> мультиплеерную)
    return " ".join(f'"{t}"*' for t in tokens)


@mcp.tool()
def memory_recent(n: int = 20) -> str:
    """Последние n сообщений из журнала диалогов (user/assistant), хронологически."""
    n = max(1, min(int(n), 200))
    db = conn()
    rows = db.execute(
        "SELECT ts, role, text FROM msgs ORDER BY id DESC LIMIT ?", (n,)
    ).fetchall()
    db.close()
    if not rows:
        return "Журнал пуст."
    lines = [f"[{fmt_ts(ts)}] {role}: {text}" for ts, role, text in reversed(rows)]
    return "\n".join(lines)


@mcp.tool()
def memory_search(query: str, limit: int = 10) -> str:
    """Полнотекстовый поиск по журналу диалогов (FTS5). Вернёт совпадения, новые сверху."""
    q = fts_query(query)
    if not q:
        return "Пустой запрос."
    limit = max(1, min(int(limit), 50))
    db = conn()
    try:
        rows = db.execute(
            "SELECT m.ts, m.role, snippet(fts, 0, '[', ']', ' … ', 24), m.sid "
            "FROM fts JOIN msgs m ON m.id = fts.rowid "
            "WHERE fts MATCH ? ORDER BY m.ts DESC LIMIT ?",
            (q, limit),
        ).fetchall()
    except sqlite3.OperationalError as e:
        db.close()
        return f"Ошибка поиска: {e}"
    db.close()
    if not rows:
        return "Ничего не найдено."
    lines = [f"[{fmt_ts(ts)}] {role} ({sid[:12]}): {frag}" for ts, role, frag, sid in rows]
    return "\n".join(lines)


if __name__ == "__main__":
    mcp.run()
