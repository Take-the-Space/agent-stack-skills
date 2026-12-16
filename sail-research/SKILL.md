---
name: sail-research
scope: infra
description: Sail Research (api.sailresearch.com) as a custom provider in OpenCode — writing the provider and model blocks, declaring modalities in capabilities, choosing a completion_window, and decoding 400s such as "does not support image input", rejected completion_window, or "the request was rejected". Use when adding or fixing sail models in opencode.json, when a Sail request returns 400, or when a Sail model refuses images.
---


# Sail Research in OpenCode

Sail is an OpenAI-compatible gateway: one key, one base URL, many vendor models under `vendor/Model` ids. OpenCode declares it as a custom provider, so **everything OpenCode knows about a model's abilities comes from your config** — nothing is discovered automatically.

Provider config that works on this machine lives in `~/.config/opencode/opencode.json` under `providers.sail`; read it before editing.

## Steps

1. **Establish the key.** `settings.apiKey` in the provider block, or the env var named in `env: ["SAIL_API_KEY"]`.
   Done when `GET https://api.sailresearch.com/v1/models` returns 200 and a list of ids.
2. **Take model ids from that list, verbatim.** `modelID` must match the gateway id exactly (`deepseek-ai/DeepSeek-V4.1-Flash-1017`); the alias key is what you type in OpenCode (`sail/deepseek-v4.1-flash-1017`).
   Done when every `modelID` you wrote appears in the `/v1/models` output.
3. **Declare modalities per model.** `capabilities.input` is an array drawn from `text | audio | image | video | pdf`, default `["text"]`. An image the model cannot take is refused **locally** by OpenCode with `model '...' does not support image input` before any request is sent — so a wrong `input` hides the model from attachments, and an over-broad one just relocates the error to Sail's 400. Use the matrix below; it is measured, not guessed.
   Done when each model's `input` matches its row in the matrix.
4. **Set a completion window only when you want one.** Omit it for default speed (`asap`). `body.metadata.completion_window: "balanced"` is the slower/cheaper tier and is the only other value that works on synchronous requests. Weights are per model, so a value accepted on one model can 400 on another.
   Done when a live chat request returns 200.
5. **Verify in the running install, not in the file.** `opencode models | Select-String sail/` lists what OpenCode actually loaded; then send one real request per new model (Reference: probe snippets).
   Done when the model is listed *and* its probe returns 200.

## Reference: verified capabilities (2026-10-22)

| gateway id | image | notes |
| --- | --- | --- |
| `moonshotai/Kimi-K3` | **yes** | best default for screenshots; tools + vision |
| `moonshotai/Kimi-K2.6` | **yes** | older Kimi, accepts images |
| `zai-org/GLM-5.3-Flash` | **yes** | fast vision option; reasoning effort unverified |
| `google/gemma-4-31B-it` | **yes** | open-weights, vision |
| `nvidia/Gemma-4-31B-IT-NVFP4` | **yes** | same weights, NVFP4 |
| `zai-org/GLM-5.3` | no | reasoning effort `minimal…max` accepted |
| `deepseek-ai/DeepSeek-V4.1-Flash` | no | text only |
| `deepseek-ai/DeepSeek-V4.1-Flash-1017` | no | text only |
| `deepseek-ai/DeepSeek-V4-Pro-0813` | no | text only |
| `deepseek-ai/DeepSeek-V4-Flash-0731` | no | text only |
| `openai/gpt-oss-120b` | no | text only |
| `google/gemma-4-12B-it` | no | text only |
| `Qwen/Qwen3.6-35B-A3B` | no | synchronous use impossible: only supports `completion_window: flex`, which is background/batch |

DeepSeek on Sail is **text only, all variants**. Images sent to it fail no matter what `capabilities.input` says. If a workflow needs screenshots, it needs a vision row from this table (Kimi K3 in the Telegram bot is a `/model` switch away), not a config tweak.

## Provider block

```jsonc
"providers": {
  "sail": {
    "name": "Sail Research",
    "env": ["SAIL_API_KEY"],
    "package": "@opencode/ai/providers/openai-compatible",
    "settings": { "baseURL": "https://api.sailresearch.com/v1", "apiKey": "sk_..." },
    "models": {
      "kimi-k3": {
        "modelID": "moonshotai/Kimi-K3",
        "name": "Kimi K3 (vision)",
        "capabilities": { "tools": true, "input": ["text", "image"] }
      },
      "glm-5.3-balanced": {
        "modelID": "zai-org/GLM-5.3",
        "name": "GLM-5.3 (balanced)",
        "body": { "metadata": { "completion_window": "balanced" } },
        "capabilities": {
          "tools": true,
          "input": ["text"],
          "reasoning": { "supported": true, "effort": ["minimal", "low", "medium", "high", "xhigh", "max"] }
        }
      }
    }
  }
}
```

Model-level `body` is merged into the request, which is how one gateway id becomes two selectable models (`balanced` vs default). `capabilities.reasoning.effort` is only known-good for the GLM 5.3 family — test before declaring it elsewhere.

## Decoding 400s

| message | meaning | move |
| --- | --- | --- |
| `model 'X' does not support image input` (`param: messages`) | gateway refuses the modality | pick a vision row; do not add `image` to `input` |
| `The request was rejected. Possible causes: input exceeds the model's maximum context length, or the request contains invalid parameters.` | generic rejection; with images it often means a malformed or 1×1 image | retry with a real photo ≥ 100 px before suspecting modality |
| `completion_window "flex" is only available for background responses` | `flex` is batch/background only | use `asap` or `balanced` |
| `completion_window "priority" is retired` | dead value | use `asap` or `balanced` |
| `does not support synchronous requests without a sync-compatible completion_window; this model supports: flex` | model is batch-only | exclude it from interactive use |

The generic message is the trap: it is what a broken image payload returns, so it reads like a parameter bug while the real cause is the picture. Sail states the modality explicitly only when the payload passed validation.

## Probe snippets

List models:

```powershell
Invoke-RestMethod https://api.sailresearch.com/v1/models -Headers @{ Authorization = "Bearer $env:SAIL_API_KEY" }
```

Image acceptance for one model (a real JPEG, not a 1×1 pixel):

```powershell
$b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$env:TEMP\probe.jpg"))
$body = @{ model = 'moonshotai/Kimi-K3'; max_tokens = 40; messages = @(@{ role = 'user'; content = @(
  @{ type = 'text'; text = 'Describe this image in 5 words.' },
  @{ type = 'image_url'; image_url = @{ url = "data:image/jpeg;base64,$b64" } }) }) } | ConvertTo-Json -Depth 10
Invoke-RestMethod https://api.sailresearch.com/v1/chat/completions -Method Post -ContentType 'application/json' `
  -Headers @{ Authorization = "Bearer $env:SAIL_API_KEY" } -Body $body
```

## Gotchas

- A plaintext `apiKey` in `opencode.json` is a copy that outlives rotation; prefer the env var and treat the file as a secret.
- The daemon that serves chat (Telegram bot, background service) needs `SAIL_API_KEY` in *its* environment — a key exported in one shell fixes nothing.
- After editing config, restart the consumer. Running sessions keep the model list they started with.
