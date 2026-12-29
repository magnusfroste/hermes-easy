# Environment Variables

Set these in Easypanel under the service's **Environment** tab. Values in `docker-compose.yml` are read via `${VARIABLE}`.

## Model / endpoint

| Variable | Example | Description |
|----------|---------|-------------|
| `OPENAI_BASE_URL` | `https://api.example.com/v1` | OpenAI-compatible endpoint |
| `OPENAI_API_KEY` | `sk-...` or `dummy` | API key (must be set even if the endpoint doesn't require auth) |
| `HERMES_EASY_MODEL` | `openai-api/gpt-5.6-luna` | `provider/model`: the prefix is an id from `HERMES_PROVIDERS` or a catalogue slug, and the seed splits it. A bare name works with `HERMES_EASY_PROVIDER` beside it. Written into `config.yaml` by the boot seed. |
| `HERMES_EASY_PROVIDER` | *(empty)* | Only for the bare-name spelling of `HERMES_EASY_MODEL`. With it set, a `/` in the model is part of the model id (a Hub path such as `unsloth/…`, or a served name such as `garageai/auto`). |
| `HERMES_EASY_CONTEXT_LENGTH` | *(empty)* | The model's context window in tokens, written to `model.context_length`. Set it when the endpoint does not report one (a router such as `garageai/auto`): Hermes otherwise assumes 256,000 and compresses too late for a smaller model, so a long session fails instead of being summarised. Empty = Hermes detects it. |
| `HERMES_MODEL_BASE_URL` | *(empty)* | Only for an endpoint the catalogue does not know. Empty makes the seed **remove** `model.base_url`. |

**Why `HERMES_EASY_*` and not `HERMES_MODEL`.** `HERMES_MODEL` is Hermes' own variable: the
TUI, cron and ACP read it as a startup model, and `resolve_startup_model_route`
(`hermes_cli/model_switch.py`) splits `X/Y` into provider `X` + model `Y` whenever `X` is a key
under `providers:`. Measured 2026-10-27: an endpoint serving a model called `garageai/auto`
behind a provider called `garageai` got requests for plain `auto` from those paths, while
`config.yaml` said otherwise (upstream #123997, #118153). The `HERMES_EASY_*` names are read by
the boot seed only. A panel that still says `HERMES_MODEL` / `HERMES_PROVIDER` keeps working --
compose reads them as fallbacks, the boot log says so -- but the container gets both old names
**blank**, so Hermes never sees them.

The seed also warns when a model's own prefix collides with a provider: when a `HERMES_PROVIDERS`
id or display name (or any `providers:` key in `config.yaml`) equals the part before the `/` of
the model it wrote, and when a `providers:` entry not declared in `HERMES_PROVIDERS` points at
the same `base_url` as one that is (a leftover from the UI or from an earlier name -- the seed
leaves undeclared entries alone, so a renamed provider keeps its old name alive).

### Why these go through config.yaml

### An endpoint you host is a provider of its own

| Variable | Example | Meaning |
|---|---|---|
| `HERMES_PROVIDERS` | `house\|House endpoint\|https://your-endpoint/v1\|PRIVATE_LLM_API_KEY` | One record per endpoint: `id\|name\|base_url\|KEY_ENV_VAR[\|api_mode]`, several separated by `;`. |
| `PRIVATE_LLM_API_KEY` | `sk-…` | The key itself, in the variable the record names. Any variable name works; this one already exists here. |

Each record becomes a `providers:` entry in `config.yaml`, which Hermes resolves as
`source='user-config'` with its own wire protocol, key variable and base URL, overriding
nothing. So your own box and every hosted provider are loaded at boot and the person switches
between them at runtime with `/model`. `api_mode` defaults to `chat_completions`, which is what
vLLM, Ollama and llama.cpp serve; `anthropic_messages` and `codex_responses` are the others.

**Name the entry for its role, not its hardware.** The id is what `/model` shows and what
`HERMES_EASY_PROVIDER` selects, and the box behind it gets replaced -- today a DGX serving GLM, next
month vLLM or Unsloth serving something else. `house`, `private`, `onprem` and `lab` age well;
`dgx` and `glm` do not. The boot seed refuses the bare word `custom`: Hermes treats a stored
bare `custom` as corrupt state from an old model-switch bug and self-heals it to the first entry
it finds (`providers.py:456`).

`model.provider` takes the entry's **bare** key -- `house`, not `custom:house`. Verified against
the image 2026-09-20: `resolve_provider_full` tries `providers.<raw name>` first, and
`custom:house` resolves to `None` for a keyed entry, because the `custom:` form addresses the
legacy `custom_providers:` **list** instead. Earlier revisions of this file said otherwise.

**Do not reach a private endpoint through another provider's variables.** Both shortcuts look
like they work and then take something else away:

- `OPENAI_BASE_URL` redirects the **real** OpenAI provider. Measured 2026-09-20: a local DGX
  cluster was wired in exactly this way with `OPENAI_API_KEY` holding the cluster's key. The
  agent reached the cluster and could no longer reach OpenAI at all, with nothing saying so --
  and switching model in `/model` would have sent `gpt-*` to a machine that has never heard
  of it.
- Borrowing the provider the catalogue infers from the model name is worse. A model served as
  `glm-5.3-flash` resolves to provider `zai` whatever provider you meant, and the session
  dies with *"No usable credentials found for provider 'zai'. Set GLM_API_KEY, ZAI_API_KEY,
  Z_AI_API_KEY"* -- for a model running on hardware in the next room. Setting `GLM_BASE_URL`
  and `GLM_API_KEY` does work, and is still a lie: the day that box serves Qwen, the name
  resolves somewhere else again.

The boot seed prints one line per declared provider, and warns when the key variable a
provider names is empty -- because that failure otherwise surfaces much later, inside a
session, naming the provider and not the variable.

**A self-hosted endpoint serves the name IT chose, not the name the weights were published
under.** Measured 2026-09-20: a local DGX cluster was added as `OPENAI_BASE_URL` and
`HERMES_MODEL` was set to the repository slug of the weights,
`local-inference-lab/GLM-5.3-Flash-NVFP4-Spark`, while vLLM served the same model as plain
`glm-5.3-flash`. The agent started, reported `provider_configured: true`, and answered
HTTP 404 to every call for a day. Ask the endpoint before guessing:

```bash
curl -sS "$OPENAI_BASE_URL/models" -H "authorization: Bearer $OPENAI_API_KEY"
```

Since then the boot seed asks for you whenever the endpoint is given by URL, and prints either
`the endpoint serves '<name>'` or a warning listing the names it does serve. It is a warning,
not a refusal: a model server can legitimately be asleep when the agent boots.

`HERMES_MODEL` on its own does nothing for the gateway (and since 2026-10 this repo no longer
passes it at all, see above). The active model is read from `config.yaml` and
only from there — `tui_gateway/server.py:1423` takes `(model, provider)` "by config.yaml
— and ONLY config", and `hermes_cli/config.py:2989` states that "a truthy configured
model wins over `HERMES_MODEL`". The image ships:

```yaml
model:
  default: anthropic/claude-opus-4.6
  provider: auto
  base_url: https://openrouter.ai/api/v1
```

So before the boot seed wrote these keys, two agents whose Environment panels read
`HERMES_MODEL=openai/gpt-5.6-luna` had both been running Claude Opus through OpenRouter
for a day. Only the agent that lacked an `OPENROUTER_API_KEY` showed anything, and what
it showed was `payment / credit error` — nowhere near the real cause. Measured 2026-09-11.

Two traps in the values themselves:

- **The model name must be bare.** `openai/gpt-5.6-luna` is forwarded to the endpoint
  verbatim and returns `HTTP 404: The model 'openai/gpt-5.6-luna' does not exist`; in
  other code paths the prefix is looked up as a provider and fails with
  `Unknown provider`. The seed logs a warning if the value contains a `/`.
- **The slug is `openai-api`, not `openai`.** `hermes config set model.provider openai`
  is accepted by the config writer and then fails at inference with
  `Unknown provider 'openai'`. `openai-codex` is the ChatGPT-subscription route, a
  different thing. The catalogue holds 79 slugs; `hermes model` lists them, but it
  requires a real terminal and refuses to run through a pipe.

`model.base_url` must be **removed**, not overwritten, when you switch to a catalogue
provider — a leftover `openrouter.ai` there contradicts the provider, and
`auxiliary_client.py:4136` carries a warn-once for exactly that state. The seed does this
whenever `HERMES_MODEL_BASE_URL` is empty.

### Private AI / your own endpoint

An endpoint of your own is not in the catalogue. It needs a **named** entry under
`providers:`, and `model.provider` set to that entry's **bare key** (`house`). The
`custom:<name>` form belongs to the legacy `custom_providers:` list, not to this one:

```yaml
providers:
  house:
    base_url: https://your-endpoint/v1
    key_env: PRIVATE_LLM_API_KEY     # the NAME of the env var, not the key itself
    default_model: your-model
    api_mode: chat_completions
model:
  default: your-model
  provider: house            # the entry's bare key, not custom:house
```

Never a bare `custom`: with the bare form the entry name is lost and the key has to be
persisted in clear text in `config.yaml` (`runtime_provider_custom.py:220`). `key_env` names a
variable instead, so the key stays in the Easypanel panel and never lands on the data volume —
the same rule as `SUPABASE_MCP_KEY`.

`HERMES_PROVIDERS` writes this block for you at every boot, which is what the paragraph above
describes; the hand-written form is here because it is what the entry looks like, and for an
endpoint you want on one agent only.

By hand it is `hermes config set providers.house.base_url …` (dotted keys create the nested
entry — verified), once per agent; it persists on the volume across Redeploys.

## Provider API keys (switch model/provider from the dashboard)

Set any of these and you can switch between providers live in Hermes via the
`/model` command in the dashboard. Leave blank to disable a provider.

| Variable | Provider |
|----------|----------|
| `OPENROUTER_API_KEY` | OpenRouter (multi-model aggregator) |
| `ANTHROPIC_API_KEY` | Anthropic Claude |
| `GEMINI_API_KEY` | Google Gemini |
| `DEEPSEEK_API_KEY` | DeepSeek |
| `GROQ_API_KEY` | Groq |
| `XAI_API_KEY` | xAI Grok |
| `MISTRAL_API_KEY` | Mistral |
| `OPENAI_BASE_URL` + `OPENAI_API_KEY` | Any OpenAI-compatible endpoint (vLLM, Ollama, custom) |

## Dashboard auth (required)

Hermes v0.21 (2026.9) changed the rule: the dashboard **refuses to bind on 0.0.0.0
without an auth provider**. `HERMES_DASHBOARD_INSECURE` is a no-op upstream (it only logs a
warning), so this repo no longer passes it. Since Easypanel reaches the container over the Docker
network, the bind is always non-loopback, so a password is mandatory:

```
HERMES_DASHBOARD_BASIC_AUTH_USERNAME=alice
HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=s3cret
HERMES_DASHBOARD_BASIC_AUTH_SECRET=<openssl rand -hex 32>
```

> **Fails closed:** without these the log says `Refusing to bind dashboard to 0.0.0.0`
> and the dashboard never comes up, while the gateway keeps running. Check the
> container log first when the Domain answers 502.

| Variable | Description |
|----------|-------------|
| `HERMES_DASHBOARD_BASIC_AUTH_USERNAME` | Login username |
| `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD` | Plaintext password (hashed in memory at startup). Wins over the hash below when both are set. |
| `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH` | Instead of the plaintext password, so the panel never holds it in clear. Leave `…_PASSWORD` empty when using it. Compute it in the container: `cd /opt/hermes && python3 -c "from plugins.dashboard_auth.basic import hash_password; print(hash_password('s3cret'))"`. The hash contains `$`, so put it in single quotes in the panel or compose expands it. |
| `HERMES_DASHBOARD_BASIC_AUTH_SECRET` | HMAC signing key for session tokens — sessions die on restart without it |
| `HERMES_DASHBOARD_PUBLIC_URL` | Optional. The Domain the dashboard is reached at, e.g. `https://hermes.example.com`, so login redirects and cookie paths are built for it. Blank counts as unset. |

The container has a healthcheck against `http://127.0.0.1:9119/api/health`, which needs no
login and answers `{"ok":true,...}`. It says the dashboard is up, not that the gateway or the
model endpoint is.

## Ceilings for one agent

So that one runaway script, browser or loop cannot take the server, or the model, from everyone else.

| Variable | `docker-compose.yml` | `docker-compose.easypanel.yml` | Description |
|----------|------|------|-------------|
| `HERMES_EASY_MEMORY` | none | `4g` | Memory, without swap. The 1 GB of `/dev/shm` counts towards it. At the ceiling the kernel ends a process inside the container, never on the host |
| `HERMES_EASY_CPUS` | none | `4` | Processor cores |
| `HERMES_EASY_PIDS` | none | `1024` | Processes and threads |
| `HERMES_EASY_SUBAGENTS` | *(empty)* | `3` | Subagents working at the same time, written to `delegation.max_concurrent_children` at boot. Upstream's default is 10. Empty: the seed leaves the setting alone. Keep it below the number of requests the endpoint lets one key have open |

Measured in a week of ordinary use without the browser: 0.9 GB and 120 processes at most.

## Webapp (Desktop in a browser tab)

| Variable | Description |
|----------|-------------|
| `HERMES_EASY_WEBAPP_URL` | The Domain the Webapp is reached at, e.g. `https://hermes.example.com`, pointed at container port `9120`. Set: the seed writes `webapp.enabled: true`, `host: 0.0.0.0`, `port: 9120` and `public_url` to `config.yaml`. Empty: `webapp.enabled: false`, upstream's default. Must start with `http://` or `https://`. |

Upstream has no environment variable for this; `hermes-easy` adds this one because the panel
only offers variables. The Webapp uses the dashboard's sign-in, so the three
`HERMES_DASHBOARD_BASIC_AUTH_*` variables cover it too, and no Nous account is needed. Upstream's
Desktop "Web Access" pane is a different route that does use Nous sign-in.

## Tab title and icon (optional, per agent)

| Variable | Description |
|----------|-------------|
| `HERMES_EASY_LABEL` | Name in the browser tab: `Hermes 04` gives `Hermes 04 · Hermes Agent`, and an icon with the label's number (`04`), or the first letters of two words (`Odoo agent` → `OA`), on a colour picked from the label. |
| `HERMES_EASY_ICON` | Your own icon instead: an `https://` address of a `.png`, `.svg` or `.ico` (32×32 or 64×64) that the browser can fetch, e.g. the customer's logo. |
| `HERMES_EASY_COLOR` | Colour of the generated icon, e.g. `#0a5c9e`. Ignored when `HERMES_EASY_ICON` is set. |

Set only on the agents you want changed; all empty gives upstream's title and icon. Upstream has
no setting for either, so the seed rewrites the container's copy of `web_dist/index.html` from an
untouched original on every boot. Hermes itself is not changed: an image update brings a fresh file
that is simply patched again, and if a future page has no title or icon tag to replace, upstream's
page is shown. The sign-in page keeps its own title. Browsers cache icons hard: reload with
Ctrl+Shift+R after a change.

## Computer use: a screen for the agent (optional, per agent)

Set `HERMES_TAG=latest-desktop` and Deploy (a restart is not enough: the tag is read when the
image is built). That is upstream's own image with a small desktop in it; a pinned version has
one too, such as `v1.0.4-desktop`. The boot script then installs the driver that clicks and
types, once, on the data volume, and lets the screen start when the agent needs it. The log says
`[hermes-easy] computer use: ...`. Watch the screen, or take over for a login, in the Screen pane.

- The agent drives a screen of its own inside the container, not the server's or yours. What you
  sign in to on that screen, the agent can use afterwards.
- The model must read images to use screenshots well. With `HERMES_EASY_PROVIDER=openai-api` the
  boot script shows your endpoint a small test picture. If the model reads it, and the server
  takes 110 pictures in one request (vLLM: `--limit-mm-per-prompt '{"image": 128}'`; Hermes keeps
  up to 100 screenshots in a conversation), screenshots go straight to it: `model.supports_vision` is turned on, and the agent talks to the endpoint over
  `/chat/completions` (`model.api_mode`) instead of `/responses`, for everything it does. Set
  either one yourself and both are left alone. With other providers Hermes decides as usual.
- A screen needs 1.5 GB of free memory to start, and stops after 30 minutes unused.
- Chromium locks its profile to the container it runs in. The boot script removes such a lock when
  it names a container that is gone, so a saved login still opens after a Deploy.
- Upstream calls Linux support alpha. Empty `HERMES_TAG` and Deploy to go back.

## Networking

No host port is published. Give the service a **Domain** in Easypanel pointing at
container port `9119`, and a second one at `9120` for the Webapp; Traefik does the rest. `APP_PORT` and `APP_BIND` from earlier
versions of this repo are gone: a `ports:` binding makes a second Hermes on the same
host fail with "port is already allocated" while Easypanel still reports success.

## Image updates

| Variable | Default | Description |
|----------|---------|-------------|
| `PULL_POLICY` | — | **Unused.** The image is built from the `Dockerfile`, and the base tag is re-resolved on every build by `pull: true`. |
| `HERMES_TAG` | (empty = `latest`) | Docker Hub tag. Since v0.22.0 upstream moves `latest` and `stable` only when a release is cut (before that, `latest` was rebuilt from `main` several times a week). Pin a release tag such as `v0.23.1` (not a `canary` tag, which is a daily pre-release) when every redeploy must give the same image even after the next release. |

## How a session sees the keys (Hermes 2026.9.24 and later)

The gateway multiplexes profiles and reads a profile's secrets through a scope built from
`<home>/.env` and configured secret sources -- never from the container's environment. The
boot seed therefore writes the keys it manages to `/dev/shm/hermes-easy.env` (tmpfs: in memory,
gone with the container, never on the data volume) and configures Hermes' `secrets.command`
source to read it. Nothing to set; it is why `SUPABASE_MCP_KEY`, `SUPABASE_ADMIN_KEY`,
`PRIVATE_LLM_API_KEY` and the `*_API_KEY` variables work inside a session. The boot log line
`secrets for sessions: N value(s)` says how many keys went in. Without this, the symptom is an
MCP server that answers 401 in every session while the same key works from a shell, and a
private endpoint whose key reads as "empty/unset".

## Your own variables reach the container

Every variable in the Easypanel Environment panel is passed to the container (the compose file
loads the panel's `.env`), not only the ones this documentation names. So an MCP server you add
by hand may refer to `${ODOO_URL}` and `${ODOO_API_KEY}` in `config.yaml`, and setting those two
in the panel is enough: the boot seed sees the references and exports them into the secrets
file sessions read (previous section).

## Persistence

All state lives in the named volume mounted at `/opt/data`: `config.yaml`, `SOUL.md`, sessions,
memories, skills, cron, and the packages the agent installs itself. A Redeploy keeps it. Durable
*system* packages (apt) do not survive a redeploy; those belong in the Dockerfile.

One folder on the volume is not kept: Hermes deletes what has been idle for 24 hours in
`/opt/data/cache/scratch`, its folder for temporary files. The boot seed therefore creates
`/opt/data/rapporter` and writes a marked block in `SOUL.md` telling the agent to save finished
files there. Nothing cleans that folder. The block is rewritten at every boot.

| Variable | Default | Meaning |
|---|---|---|
| `NPM_CONFIG_PREFIX` | `/opt/data/.local` | Where the agent's own `npm install -g` lands: on the volume, on PATH. |
| `UV_TOOL_DIR` / `UV_TOOL_BIN_DIR` | `/opt/data/.local/uv-tools`, `/opt/data/.local/bin` | Same for `uv tool install`. |
| `PLAYWRIGHT_BROWSERS_PATH` | image default | Leave unset; compose does not pass it. The image ships Chromium and points this at it (`/opt/hermes/tools` on v0.22 through v0.23.1). An empty value, or the old `/opt/hermes/.playwright`, leaves the browser tool looking in an empty directory. |
| `HERMES_UID` / `HERMES_GID` | `10000` | The runtime user. |

Variables that older versions of `example.env` listed and the seed still honours:
`HERMES_MODEL` / `HERMES_PROVIDER` (read as `HERMES_EASY_MODEL` / `HERMES_EASY_PROVIDER` when
those are empty, never passed on to Hermes), `HERMES_MODEL_BASE_URL` (an endpoint
the catalogue does not know; empty removes `model.base_url`), `OPENAI_BASE_URL` (repoints the
*real* OpenAI provider -- a private box belongs in `HERMES_PROVIDERS` instead),
`SUPABASE_SKILLHUB_URL` (alias of
`SUPABASE_MCP_URL`; `-` disables the skillhub server).

## Running multiple Hermes instances

One Easypanel service per Hermes (separate `data` volume), each with its own Domain.
Nothing else to manage: there are no host ports. The container's internal port is
`9119` for all of them. Give each its own `HERMES_AGENT_ID` and `SUPABASE_MCP_KEY`.

## Supabase MCP (shared data for a fleet of agents)

Pairs with [skillhub](https://github.com/magnusfroste/skillhub): Studio's MCP
server behind Kong key-auth, one key per agent.

| Variable | Example | Description |
|----------|---------|-------------|
| `SUPABASE_MCP_URL` | `https://skillhub.example.com/mcp` | Streamable-HTTP MCP endpoint |
| `SUPABASE_MCP_KEY` | `MCP_KEY_03` value from the Supabase service | Sent as header `apikey` (not `Authorization: Bearer` — Kong ignores that) |
| `HERMES_AGENT_ID` | `agent_03` | Identifier in the shared data; same number as the key slot |

At every boot the compose `command` seeds `config.yaml`:

```yaml
mcp_servers:
  supabase:
    url: https://skillhub.example.com/mcp
    headers:
      apikey: ${SUPABASE_MCP_KEY}
    enabled: true
    timeout: 120
```

The key itself is never written to the volume; Hermes resolves `${SUPABASE_MCP_KEY}`
from the container environment when it connects.

`HERMES_AGENT_ID` appends one marked block to `SOUL.md`: the agent's identifier, and the
handful of house rules that have to arrive before the agent has read anything. It names tools
explicitly, because with this many MCP tools Hermes pools them as *deferred* and the agent sees
only names and about 60 truncated characters — a rule that says "follow the conventions" reaches
nobody. What the block says, and why each line is there:

- **Run `skillhub_overview` at the start of a session** — the one call that shows what exists.
- **Search before you ANSWER from that data** — a colleague may have written down how it has to
  be read, and reading it wrong yields a confident wrong number rather than an error.
- **Search before you RESEARCH anything, whatever the subject.** Added 2026-09-21 after watching
  the first agent on a client install research an ERP system from scratch: it deliberated five
  times over whether the answer-rule applied to a web-research task, concluded "do it anyway to
  follow convention", and ran `skillhub_overview` twice on the way. The reason that actually
  applies to research — somebody may have done this last week — was in none of the rules it had.
- **Anything worth keeping goes INTO the store, not into a file in your workspace.** Same
  session: the agent's plan was "save the report to a file in the workspace… I might also save a
  note to skillhub". The store was the afterthought and the container's filesystem was the
  default, which is exactly backwards — that filesystem is gone at the next restart.
- **Run `skillhub_rules` before writing** — the rules decide table, note or skill.
- **Read whole objects with `skillhub_read`**, not from a search excerpt.

Both the MCP block and this one are re-applied on every boot, so edit the env, not the files. Restrict tools by adding under the same block by hand:

```yaml
    tools:
      exclude: [apply_migration]
```

Verify from the dashboard: `/reload-mcp`, then ask the agent to run `list_tables`.

## AnythingLLM documents

Company documents already embedded in AnythingLLM, searched through
[anythingllm-mcp](https://github.com/magnusfroste/anythingllm-mcp): one key per agent, and per
key the workspaces it may search. Nothing is copied; AnythingLLM does the embedding as before.

| Variable | Example | Description |
|----------|---------|-------------|
| `ANYTHINGLLM_MCP_URL` | `http://anythingllm-mcp:8000/mcp` | The bridge on the easypanel network. The alias comes from the bridge's own compose file, so it is the same on every Easypanel; the `app_<project>_<service>` address Easypanel shows does not exist unless that service has a Domain. |
| `ANYTHINGLLM_MCP_KEY` | the value after `agent11:` in the bridge's `MCP_KEYS` | Sent as `Authorization: Bearer`. Ends in `_KEY`, so sessions receive it like every other key. |
| `ANYTHINGLLM_MCP_NAME` | `chat` | Name of the server in this agent. Default `anythingllm`. |

With both URL and KEY set, every boot writes:

```yaml
mcp_servers:
  anythingllm:            # or ANYTHINGLLM_MCP_NAME
    url: http://anythingllm-mcp:8000/mcp
    headers:
      Authorization: Bearer ${ANYTHINGLLM_MCP_KEY}
    enabled: true
    timeout: 180
```

and a marked block in `SOUL.md` of three lines: that the company's documents are on that server, to
look there before answering a question about them, and to start with `list_knowledge_bases`. The
block is a pointer only. With many MCP tools Hermes keeps them deferred and shows the model no
server instructions, so an agent has to be told once that the documents exist; which tools there
are and how to work with them is what the server answers on that first call (anythingllm-mcp
0.3.1+), so this text does not change when the server does. The timeout is 180 seconds because the
server's answering tool waits for a language model.

Which workspaces the agent sees is decided in the bridge, not here: a fixed list per key
(`ACCESS`), or, for a person's own agent, the workspaces of its owner in Authentik (`OWNERS`,
anythingllm-mcp 0.2.0+), so the agent follows whatever the person's admin gives them. Unsetting the
variables removes the `SOUL.md` block but leaves the server entry, so an entry added by hand under
the same name survives; remove it with `hermes config unset mcp_servers.<name>`.

Verify: the boot log shows `mcp_servers.<name> -> …`, then ask the agent to run
`list_knowledge_bases`.

## Reports

Reports the agent publishes for people to open in a browser, through
[AgentReports](https://github.com/magnusfroste/agentreports): one key per agent, every publish a
version, and the start page built by the server, not by the agent.

| Variable | Example | Description |
|----------|---------|-------------|
| `REPORTS_MCP_URL` | `https://reports.example.com/mcp` | The site's MCP endpoint. |
| `REPORTS_MCP_KEY` | the value after `hermes-ana:` in the site's `MCP_KEYS` | Sent as `Authorization: Bearer`. Ends in `_KEY`, so sessions receive it like every other key. |
| `REPORTS_MCP_NAME` | `rapporter` | Name of the server in this agent. Default `reports`. |

With both set, every boot writes `mcp_servers.reports` (or `REPORTS_MCP_NAME`) the same way as the
documents above, with `timeout: 120`, and a marked block in `SOUL.md`: publish with
`publish_report` and hand back the link instead of pasting a long report into the chat, read
`report_style` first, and mark a report `restricted` only when the person asks for it.

What the agent may see and publish is decided by the site, not here. With two levels
(`RESTRICTED_GROUP`), a key in `RESTRICTED_KEYS` has the restricted level, and a person's own
agent in `AGENT_OWNERS` (AgentReports 0.4.0+) has its owner's level in Authentik, so it follows
whatever the person's admin gives them. Unsetting the variables removes the block and leaves the
server entry, as above.

Verify: the boot log shows `mcp_servers.<name> -> …`, then ask the agent to run `list_reports`.

## Other systems

Any other system that has an MCP server over HTTP and a key per user or agent, for example an ERP.

| Variable | Example | Description |
|----------|---------|-------------|
| `HERMES_MCP_SERVERS` | `erp\|https://erp.example.com/mcp\|ERP_MCP_KEY` | One record per system: `name\|url\|KEY_ENV_VAR[\|Header-Name]`, separated by `;`. |
| `ERP_MCP_KEY` | the key from that system | The variable named in the record. Must end in `_KEY`, `_TOKEN` or `_SECRET`, so sessions receive it. |

The key is sent as `Authorization: Bearer <key>`. With a header name as the fourth field it is sent
as it is in that header instead, for example `erp|https://erp.example.com/mcp|ERP_MCP_KEY|X-Api-Key`.

Every boot writes `mcp_servers.<name>` with a placeholder for the key, and a marked block in
`SOUL.md` that names the systems and tells the agent to ask before it changes anything there. That
block is guidance, not a lock: what the agent can do is decided by the key, so give it a key with no
more rights than it needs.

Taking a record away, or emptying its key, removes the server and the block at the next boot. The
names `skillhub`, `supabase` and those of the documents and reports servers above are taken.

Verify: the boot log shows `mcp_servers.<name> -> …`.

## Local model (Ollama on host)

Ollama on the host is a custom endpoint, so it takes the named-entry route from
"Private AI" above. **Untested here** — there is no Ollama on this host; what is measured
is that `OPENAI_BASE_URL` and `OPENAI_API_KEY` alone do *not* move the model off the image
default, which is the whole point of the section above.

```
HERMES_EASY_MODEL=ollama/llama3.2
HERMES_PROVIDERS=ollama|Ollama|http://host.docker.internal:11434/v1|OLLAMA_KEY
OLLAMA_KEY=ollama
```

which the boot seed turns into `providers.ollama` and `model.provider: ollama` (the bare key,
not `custom:ollama`).

Leave `HERMES_MODEL_BASE_URL` empty: the endpoint comes from the `providers:` entry, and
setting `model.base_url` as well recreates exactly the contradiction described above.
