---
name: google-docs-read
scope: infra
description: Прочитать текст Google-документа по ссылке без OAuth — через HTML-эндпоинт /mobilebasic (docs.google.com/document/d/<ID>/mobilebasic), когда /edit, /export?format=txt и Docs API отвечают 401. Использовать, когда пользователь кидает ссылку на docs.google.com или просит прочитать Google Doc, а обычный webfetch отдаёт только заголовок.
---

# Чтение Google Docs без OAuth: /mobilebasic

Проверено 2026-12-15 на документе 1nVzypZ8xSwuBIN8qxg41uha2-O3CWY7WIV8qnHeWWe0.

## Что не работает

- `https://docs.google.com/document/d/<ID>/edit` — JS-приложение, в HTML только `<title>`, текста нет.
- `https://docs.google.com/document/d/<ID>/export?format=txt` — **401** (требует логин).
- `https://docs.googleapis.com/v1/documents/<ID>` с API-ключом — **401 «API keys are not supported by this API»** (Google Docs API не принимает API-ключи вообще, только OAuth2).
- Drive API (`www.googleapis.com/drive/v3/files/...`) с ключом из секрета `Google_developers_api_key` — **403 `API_KEY_SERVICE_BLOCKED`** (ключ ограничен другими API) / `PERMISSION_DENIED on the service`.

## Что работает

```bash
curl -s "https://docs.google.com/document/d/<ID>/mobilebasic" -o /tmp/opencode/mobile.html
```

Отдаёт **200** и полный HTML документа, включая текст (для документов, доступных по ссылке «читатель»). Никаких ключей не нужно.

Парсинг:

```python
import re, html
h = open('/tmp/opencode/mobile.html', encoding='utf-8', errors='ignore').read()
body = h[h.find('<body'):]
txt = re.sub(r'<style.*?</style>', '', body, flags=re.S)
txt = re.sub(r'<script.*?</script>', '', txt, flags=re.S)
txt = re.sub(r'</p>|<br\s*/?>', '\n', txt)
txt = re.sub(r'<[^>]+>', '', txt)
txt = html.unescape(txt)
txt = '\n'.join(l.strip() for l in txt.split('\n') if l.strip())
print(txt)
```

Первые ~200 байт ответа — скрипты; текст документа начинается в `div class="doc-content"` (~61-й KB в том кейсе). Не судить по началу страницы — проверять `'doc-content' in h`.

## Если /mobilebasic тоже 401

Значит документ не расшарен по ссылке → нужен OAuth (Google Docs MCP `https://docsmcp.googleapis.com/mcp/v1` с OAuth-клиентом, либо Apps Script-мост).

## Бонус: официальный Docs MCP

С 12.2026 у Google есть remote MCP-сервер `https://docsmcp.googleapis.com/mcp/v1` (Streamable HTTP, инструменты `read_doc`, `update_doc`). `initialize` и `tools/list` отвечают без авторизации, `tools/call` требует OAuth 2.0. Клиент OAuth-клиента создать в Cloud Console с галкой «Use this client for an AI-powered agent».
