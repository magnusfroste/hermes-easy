# Hermes Easy

The fastest, simplest way to run [Hermes Agent](https://github.com/NousResearch/hermes-agent) on [Easypanel](https://easypanel.io).

One compose file that Easypanel builds for you. No complex configuration. Just deploy and go.

Unsure what is Hermes and what is this repo? See
[Out of the box, and what this repo changes](#out-of-the-box-and-what-this-repo-changes).

---

## Getting Started

### 1. Create a Docker Compose service in Easypanel

In your Easypanel project: **Create Service → Docker Compose** and point it to this repo.

### 2. Connect the Git repo

Enter `https://github.com/magnusfroste/hermes-easy` as the source. Easypanel will pick up `docker-compose.yml` automatically.

Creating agents through Easypanel's API instead, with a Cloudflare tunnel rule and no Domain? Use `docker-compose.easypanel.yml` as the compose file. It is the same agent, reachable as `<project>_<service>` on Easypanel's network, without a Docker network of its own. Set `HERMES_EASY_DATA_SUFFIX` to something new for each agent, so that an agent with a reused name never opens an earlier agent's files.

### 3. Set your environment variables

Under the service's **Environment** tab, set at minimum a model provider, the dashboard
login, and (for a shared-data fleet) the Supabase MCP trio:

```
OPENAI_BASE_URL=https://api.example.com/v1   # your OpenAI-compatible endpoint, or drop both
OPENAI_API_KEY=your-key                       # OPENAI_* lines and set e.g. OPENROUTER_API_KEY
HERMES_EASY_MODEL=openai-api/gpt-5.6-luna     # provider/model; prefix = a HERMES_PROVIDERS id or a catalogue slug (plain `openai` does not exist)
HERMES_DASHBOARD_BASIC_AUTH_USERNAME=alice
HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=s3cret
HERMES_DASHBOARD_BASIC_AUTH_SECRET=<openssl rand -hex 32>
SUPABASE_MCP_URL=https://skillhub.example.com/mcp
SUPABASE_MCP_KEY=<MCP_KEY_NN from the Supabase service>
HERMES_AGENT_ID=agent_NN
```

The dashboard login is not optional: Hermes 2026.9+ refuses to start the dashboard on a
non-loopback bind without it. See [env.md](env.md) for all variables and [example.env](example.env).

`HERMES_EASY_MODEL` was called `HERMES_MODEL` until 2026-10. The old name still works in the
panel, but it is no longer passed to Hermes itself, which reads `HERMES_MODEL` on its own and
split a served name like `garageai/auto` into provider + `auto`. See env.md.

### 4. Deploy

Hit **Deploy**, then add a **Domain** on the service pointing at port `9119`. There is no
host port; the dashboard is reached through that domain. The container reports healthy once
`/api/health` answers (open without login; it covers the dashboard, not the model endpoint).

### 5. Optional: the Webapp (Desktop in a browser tab)

Hermes has two web interfaces, and they are not the same thing:

| | Dashboard (port `9119`) | Webapp (port `9120`) |
|---|---|---|
| What it is | Admin panel; its chat is the terminal UI in a browser tab | The full Hermes Desktop workspace |
| Use it for | Settings, keys, status, troubleshooting | Working with the agent day to day |
| Default | On | Off |

They use the same agent, the same `/opt/data` and the same login. To turn the Webapp on, give
each interface its own Domain:

1. Add a second **Domain** on the service pointing at port `9120`.
2. Set `HERMES_EASY_WEBAPP_URL` to that Domain, e.g. `https://hermes.example.com`, and
   **Deploy**.

Clear the variable and Deploy to turn it off again. The boot log says
`[hermes-easy] Webapp on at ...` when it is on. Two Domains are used rather than `/admin` on
one Domain because the dashboard can live under a sub-path only if the proxy strips the prefix,
which an Easypanel Domain does not do.

---

## Out of the box, and what this repo changes

Nothing in Hermes' own code is patched. Everything below is the compose file, its boot seed, or
a small image layer on top of `nousresearch/hermes-agent`.

**From upstream, unchanged:** the agent, gateway, tools and browser; the dashboard on `9119`;
the Webapp on `9120`; s6 process supervision; `/api/health`; the username/password sign-in; the
model provider catalogue; `/model` and the rest of the commands.

**Needed to make Hermes work on Easypanel:**

| What | Why |
|---|---|
| `expose` instead of `ports`, reached through Domains | Traefik routes the Domain; a host port makes a second instance fail while Easypanel reports success |
| Named volume on `/opt/data` | Everything Hermes owns survives a Redeploy |
| Boot seed writing `config.yaml` from panel variables | Easypanel only offers environment variables, and Hermes reads the model, providers and Webapp from `config.yaml` |
| `HERMES_EASY_MODEL` / `HERMES_EASY_PROVIDER` instead of `HERMES_MODEL` | Hermes reads `HERMES_MODEL` itself and can split a served name like `garageai/auto` |
| `HERMES_EASY_WEBAPP_URL` | The Webapp has no environment variable upstream; the seed writes its `webapp:` block, binds `0.0.0.0` so Traefik can reach it, and sets the public address |
| `HERMES_EASY_CONTEXT_LENGTH` | A router such as `garageai/auto` reports no context window, so Hermes falls back to 256,000 and compresses too late for a smaller model; the seed writes `model.context_length` |
| Secrets written to `/dev/shm`, read through `secrets.command` | Panel variables reach the process environment, which a session's secret scope does not read; tmpfs keeps them off the volume |
| Restart of the `gateway-default` and `dashboard` services after the seed | The image starts them before the seed runs, so they would otherwise miss its config. The seed looks in both `/run/hermes-service` (v0.23+) and `/run/service` |
| `pull: true` on the build | A Redeploy would otherwise keep a cached `latest` |
| `NPM_CONFIG_PREFIX`, `UV_TOOL_DIR`, `UV_TOOL_BIN_DIR` on the volume | Tools the agent installs survive a Redeploy |

**Good to have, not required by Easypanel:** the `healthcheck`, and `shm_size: 1gb` so Chromium
does not crash on heavier pages.

**Our own additions, unrelated to Easypanel:** `poppler-utils` and `openpyxl` in the image (see
[What this image adds](#what-this-image-adds)), and the Supabase/SkillHub MCP setup with its
`SOUL.md` agent identity. Without those variables set, the shared-store part does nothing.

If upstream later ships one of these itself, the row above should go away with it.

---

## Switching models & providers

You can switch provider/model live from the dashboard with the `/model` command.

The major providers have their **endpoints built into Hermes** — you only supply
the API key, never a URL:

| Set this env var | Provider |
|------------------|----------|
| `OPENROUTER_API_KEY` | OpenRouter (one key, many models) |
| `ANTHROPIC_API_KEY` | Anthropic Claude |
| `GEMINI_API_KEY` | Google Gemini |
| `DEEPSEEK_API_KEY` | DeepSeek |
| `GROQ_API_KEY` | Groq |
| `XAI_API_KEY` | xAI Grok |
| `MISTRAL_API_KEY` | Mistral |

For example, OpenRouter always routes to `https://openrouter.ai/api/v1` — set
`OPENROUTER_API_KEY`, pick a model in `/model`, done.

`OPENAI_BASE_URL` + `OPENAI_API_KEY` are **only** for your own
OpenAI-compatible endpoint (vLLM, Ollama, a custom box). Note: while
`OPENAI_BASE_URL` is set, Hermes treats the auto/default provider as that custom
endpoint — explicitly switching to another provider via `/model` still routes
correctly.

---

## Updating

`docker-compose.yml` builds on `nousresearch/hermes-agent:${HERMES_TAG:-latest}` and re-pulls
the base on every Redeploy. Since v0.22.0 upstream moves `latest` (and `stable`) only when a
release is cut, so an unset tag means the newest release; pin `HERMES_TAG=v0.23.1`-style tags
when you want the same image every time. Do not pin a `canary` tag: those are pre-releases
built daily from `main`.

**Last verified: v0.23.1 (2026-11-14).** On that release, through both Domains: the boot seed
restarts `gateway-default` and `dashboard` by itself, the model answers through a custom
provider, and the Webapp signs in, opens its websocket and answers a chat. Nothing in this
repo had to change between v0.23.0 and v0.23.1.

Worth knowing before the next release, because both Domains are public:

- Up to and including v0.23.1, signing out does not end a session: a copied token keeps
  working for up to 30 days, also after `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD` is changed.
  Upstream fixed this after v0.23.1 ([#153855](https://github.com/NousResearch/hermes-agent/pull/153855));
  from that release on, a new password signs everyone out.
- Up to and including v0.23.1, `/api/status` is open without sign-in and includes adapter error
  messages, which can name endpoint URLs and key variables (not the keys). Fixed upstream after
  v0.23.1 ([#154137](https://github.com/NousResearch/hermes-agent/pull/154137)). The healthcheck
  uses `/api/health` and is not affected.

## Persistence

All of Hermes's state lives in `/opt/data` (`HERMES_HOME`) on the named volume `data`
(`app_hermes_data` once Easypanel prefixes it): `config.yaml`, `SOUL.md`, sessions,
memories, skills, cron jobs, the browser profile, and the packages the agent installs
for itself (`HERMES_LAZY_INSTALL_TARGET=/opt/data/lazy-packages`, plus anything it puts
under `/opt/data/home`). A **Redeploy keeps all of it** — the container is replaced, the
volume is not.

## What this image adds

Built from the `Dockerfile` beside `docker-compose.yml`: upstream's image plus two things,
because the shared data store asks an agent to read what it was handed and then publish what
it says.

- **`poppler-utils`** — `pdftotext`, `pdfinfo`, `pdftoppm`. Measured on a 159 KB quality
  manual: 22,909 characters of text in about 90 milliseconds. Without it an agent asked to
  put that manual in the store started OCR, spent minutes on it, and was interrupted — for a
  document that was never scanned in the first place.
- **`openpyxl`**, into `/opt/hermes/.venv`, which is the interpreter Hermes' own tools run
  in. The store's loader takes CSV, so a spreadsheet has to be converted before it can be
  handed over.

Deliberately absent: `tesseract`. It is right for a scanned page and the wrong first
instinct for everything else, it costs about 100 MB with its language data, and having it
available is how an agent ends up running it on a PDF that already holds text. Add it the day
a scanned document turns up.

`HERMES_TAG` still chooses the base, and a Redeploy rebuilds on top of it.

Two things are *not* on the volume, by design:

- **Playwright browsers** ship inside the image, and the image's own
  `PLAYWRIGHT_BROWSERS_PATH` points at them (`/opt/hermes/tools` on v0.22 through v0.23.1; it
  has moved before), so they come back with every image. This compose file does **not** set the
  variable, so the image's value always wins. Do not set it in the panel: pointed at the data
  volume it finds an empty directory and the browser tool re-downloads the set, and an
  **empty** value overrides the image's `ENV` so the tool scans `$HOME/.cache/ms-playwright`
  and reports that there is no browser. Measured 2026-09-17: an agent asked to log in to a
  website found no browser, downloaded a 293 MB Chrome of its own into the volume, and still
  could not see it. Until 2026-10 this file defaulted the variable to
  `/opt/hermes/.playwright`, which later images no longer have -- the same failure again.
  `/dev/shm` is raised to 1 GB (`shm_size`) because Chromium uses it for renderer memory and
  Docker's 64 MB default crashes heavier pages.
- **System packages installed with `apt` at runtime.** Those live in the container layer
  and reset on every redeploy, and the agent cannot install them anyway: it runs as the
  unprivileged `hermes` user and the image ships no `sudo`.

  Language-level installs *are* handled by environment variables, no image build needed.
  The compose file sets `NPM_CONFIG_PREFIX`, `UV_TOOL_DIR` and `UV_TOOL_BIN_DIR` to
  `/opt/data/.local`, which is on the volume **and** already on the image's `PATH`, so
  `npm install -g <tool>` and `uv tool install <tool>` survive a redeploy and stay
  callable. Python packages Hermes installs for itself already land in
  `/opt/data/lazy-packages` (the image's own `HERMES_LAZY_INSTALL_TARGET`).

  Only real system packages need an image. The base image already has `git`, `ripgrep`,
  `curl`, `node`/`npm`/`npx`, `uv`, the `docker` CLI and, since v0.23, `tmux`; it does **not**
  have `sudo` or a full `chromium`. "Thin" here means a two-instruction file — upstream's image
  plus one `apt-get` layer, no source build, no application code — the same pattern
  `openclaw-easy` uses:

  ```dockerfile
  FROM nousresearch/hermes-agent:latest
  USER root
  RUN apt-get update && apt-get install -y --no-install-recommends \
      sudo python3-pip && rm -rf /var/lib/apt/lists/*
  ```

  Then swap the `image:` line for a `build: .` in `docker-compose.yml`; Easypanel builds it
  on Deploy. That is the only reason to add a build step here — everything else is env.

---

## What is this?

Hermes Easy is a thin wrapper around the official Hermes image — a single `docker-compose.yml` with sensible defaults and documented environment variables, optimized for Easypanel.
