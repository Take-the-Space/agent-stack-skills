#!/usr/bin/env python3
"""Journal poller (L1 fast memory): tails OpenCode's session_message table
into a local SQLite FTS5 journal for instant recall, no LLM involved.
Runs under oc_super.sh; idempotent (rowid cursor + UNIQUE(mid))."""
import json
import sqlite3
import sys
import time
from pathlib import Path

SRC = "/root/.local/share/opencode/opencode.db"
DST = "/root/oc-memory/journal/journal.db"
LOG = "/root/oc-memory/logs/journal-poller.log"
TYPES = ("user", "assistant")
BATCH = 500
INTERVAL = 15


def log(msg: str) -> None:
    line = f"{time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())} {msg}"
    print(line, flush=True)
    try:
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except OSError:
        pass


def init_dst() -> sqlite3.Connection:
    dst = sqlite3.connect(DST, timeout=10)
    dst.execute("PRAGMA journal_mode=WAL")
    dst.execute("PRAGMA busy_timeout=5000")
    dst.execute("CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT)")
    dst.execute(
        "CREATE TABLE IF NOT EXISTS msgs("
        "id INTEGER PRIMARY KEY, mid TEXT UNIQUE, sid TEXT, role TEXT, ts INTEGER, text TEXT)"
    )
    dst.execute(
        "CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5("
        "text, content='msgs', content_rowid='id', tokenize='unicode61 remove_diacritics 2')"
    )
    dst.commit()
    return dst


def get_last(dst: sqlite3.Connection) -> int:
    row = dst.execute("SELECT value FROM meta WHERE key='last_rowid'").fetchone()
    return int(row[0]) if row else 0


def set_last(dst: sqlite3.Connection, v: int) -> None:
    dst.execute(
        "INSERT INTO meta(key, value) VALUES('last_rowid', ?) "
        "ON CONFLICT(key) DO UPDATE SET value=excluded.value",
        (str(v),),
    )


def main() -> None:
    dst = init_dst()
    last = get_last(dst)
    pending = 0
    log(f"poller start, last_rowid={last}")
    while True:
        try:
            src = sqlite3.connect(f"file:{SRC}?mode=ro", uri=True, timeout=5)
            rows = src.execute(
                "SELECT rowid, id, session_id, type, time_created, data "
                "FROM session_message WHERE rowid > ? ORDER BY rowid LIMIT ?",
                (last, BATCH),
            ).fetchall()
            src.close()
            for rowid, mid, sid, mtype, ts, data in rows:
                last = max(last, rowid)
                if mtype not in TYPES:
                    continue
                try:
                    obj = json.loads(data) or {}
                    text = obj.get("text") or ""
                    if not text and isinstance(obj.get("content"), list):
                        # assistant messages: list of parts, keep type=="text"
                        text = "\n".join(
                            p.get("text", "")
                            for p in obj["content"]
                            if isinstance(p, dict) and p.get("type") == "text"
                        )
                except (ValueError, TypeError):
                    text = ""
                text = text.strip()
                if not text:
                    continue
                if len(text) > 60000:
                    text = text[:60000] + " …[обрезано]"
                try:
                    cur = dst.execute(
                        "INSERT OR IGNORE INTO msgs(mid, sid, role, ts, text) VALUES(?,?,?,?,?)",
                        (mid, sid, mtype, ts // 1000, text),
                    )
                    if cur.rowcount:
                        dst.execute(
                            "INSERT INTO fts(rowid, text) VALUES(?, ?)",
                            (cur.lastrowid, text),
                        )
                        pending += 1
                except sqlite3.IntegrityError:
                    continue
            set_last(dst, last)
            dst.commit()
            if pending >= 20:
                log(f"indexed {pending} messages, rowid={last}")
                pending = 0
        except sqlite3.Error as e:
            log(f"sqlite error (retry next cycle): {e}")
        time.sleep(INTERVAL)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
