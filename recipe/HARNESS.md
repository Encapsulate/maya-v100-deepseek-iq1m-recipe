# Wiring it into the DeepSeek Harness (DSH)

DSH reads providers from a profile patch, `$DSH_HOME/profiles/web/cordis.patch.yml`. Add the block from
`files/harness-provider.yml` under the `llm-pi-ai` provider map, restart DSH, refresh the page, and the
model is in the picker.

The block points at the **gateway on 8260**, never at the engine on 8210. That matters: the engine takes
2–5 minutes to load, and a direct request during a load fails with a transport error. The gateway starts
it, holds the request, and answers when `/health` is ok.

## Settings that matter

**Context.** Ship 16 K / 32 K / 64 K entries. The server window is fixed at 64 K, so these are
client-side limits — the 16 K entry is the cheap one for short exchanges, 64 K for real work. Raise the
server window in `maya-ds4.json` (`--max-context`) if you have the VRAM.

**Compaction.** Every entry gets `-ctx-<window>-compact-<pct>` twins at 25/35/50/65 %. They are aliases
of the same model with a different auto-compaction threshold, so the picker exposes one percentage
control per window without extra server config.

**Thinking.** Four levels, mapped to the model's own ladder:

| Picker | Sent as | Effect |
|---|---|---|
| `off` | `enable_thinking: false` | no reasoning block |
| `low` | `reasoning_effort: low` | ~2 400 reasoning chars on a proof prompt |
| `high` | `reasoning_effort: high` | default when a request names nothing |
| `xhigh` | `reasoning_effort: max` | ~4 600 chars, the model's ceiling |

Do **not** offer a `medium` slot: Maya maps `medium → high`, so it duplicates `high`.

Thinking is budgeted at about half of `max_tokens`. Below roughly 1 000 output tokens every level looks
the same because the budget cuts the reasoning first — set `maxTokens` ≥ 4 096 on any entry where the
level is supposed to matter.

## Provider block

```yaml
      maya-dsv41-local:
        displayName: "GPU · Maya V4.1"
        apiKeyEnv: DSH_OLLAMA_LOCAL_TOKEN     # unused by Maya; any local token env works
        api: openai-completions
        baseURL: http://127.0.0.1:8260/v1     # the gateway, not the engine
        timeoutMs: 3600000
        streamIdleTimeoutMs: 3600000
        compat:
          supportsDeveloperRole: false
          supportsReasoningEffort: true
          maxTokensField: max_tokens
        models:
          - id: deepseek-v4.1-flash
            name: "DeepSeek V4.1 Flash 1017 Uncensored IQ1_M — Maya V100 · NVMe (64K)"
            contextWindow: 65536
            maxTokens: 16384
            reasoningEfforts: &eff
              low: low
              high: high
              xhigh: max
              'off': none
            compat: &cmp
              thinkingFormat: qwen-chat-template
              chatTemplateKwargs:
                enable_thinking:
                  $var: thinking.enabled
                reasoning_effort:
                  $var: thinking.effort
```

Repeat the model entry for 16 K and 32 K windows with the same `reasoningEfforts`/`compat` anchors.

## Auto-selecting it

DSH keeps a startup default. To follow whatever holds the GPU, run a small timer that reads the
resident model and rewrites the `agent-default-model` entry, and clear its cache file whenever you swap
models by hand. The script used here is `dsh-sync-vram-model` with a companion detector; both are
site-specific, but the contract is simple:

- detect the resident engine by walking `nvidia-smi --query-compute-apps` → `/proc/<pid>/cmdline`
- map `maya-ds4` to provider `maya-dsv41-local`, model `deepseek-v4.1-flash`
- rewrite `agent-default-model` only when the resident model changed

Without that, set the default once by hand and leave it.

## API surface

Maya speaks OpenAI (`/v1/chat/completions`, `/v1/responses`) and Anthropic (`/v1/messages`). Streaming,
tool calls and `reasoning_effort` all work; `chat_template_kwargs.enable_thinking` and
`chat_template_kwargs.reasoning_effort` are honoured too. No API key unless you pass `--api-key`.

## Refusal ablation

Maya can project the model's refusal direction out at inference time — useful on top of the already
abliterated weights if something still declines:

```sh
./maya.sh --config maya-ds4.json --ablate-auto on     # or toggle per request with "ablate": true
```

The direction file is fetched by the setup; it costs no measurable speed.
