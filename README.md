# git-ai

`git ai` drafts a commit message for the staged diff with an LLM and opens it in
`$EDITOR` before committing. The default is a **local** Ollama model; other
providers are opt-in. Runbook: [[git-ai-runbook]].

| File | Purpose |
|---|---|
| `git-ai-commit` | the script; installed to `~/.local/bin/git-ai-commit` by `roles/git_ai` |
| `Makefile` | `make install` (runs the role), `make check [PROFILE=name]`, `make uninstall` |
| `../quantum/roles/git_ai/` | the install: script, `alias.ai`, `[ai]` config, `alias.cm` policy; it installs the version pinned in `../quantum/roles/sources/defaults/main.yml`, not this checkout |

## Providers

| `ai.provider` | Talks to | Default endpoint | Leaves the host? |
|---|---|---|---|
| `ollama` (default) | Ollama `/api/chat` | `http://127.0.0.1:11434` | no (`:cloud` models: yes) |
| `openai` | any OpenAI-compatible `/chat/completions`: llama.cpp, vLLM, OpenRouter, api.openai.com | `http://127.0.0.1:1234/v1` | only if the endpoint is not loopback |
| `lmstudio` | LM Studio (an `openai` preset) | `http://127.0.0.1:1234/v1` | no |
| `gateway` | sovereign-ai-gateway (an `openai` preset) | `http://127.0.0.1:8080/v1` | `claude-*` models: yes, tokenized by the gateway |
| `anthropic` | Claude Messages API | `https://api.anthropic.com` | yes |
| `claude-code` | the `claude` CLI, `claude -p`, using your Claude login | — | yes |
| `codex` | the OpenAI `codex` CLI, `codex exec`, using your ChatGPT/OpenAI login | — | yes |
| `copilot` | the GitHub Copilot CLI, `copilot -sp` | — | yes |
| `command` | `ai.command` via `sh -c`: prompt on stdin, message on stdout | — | yes, unless `ai.commandLocal=true` |

**Egress is refused by default.** Anything marked "yes" fails with an explanation until
`ai.allowEgress` is `true` (globally or in a profile) or you pass `--allow-egress` for one
run; it then prints a warning on every use. The route to a cloud model that keeps
invariant 1 is `gateway`: the script only ever talks to loopback, and the gateway
tokenizes before anything leaves.

## Profiles

Each provider gets its own `[ai "name"]` section; pick one with `-P name`.

**Default provider:** set `ai.profile` to a profile name (`git config --global
ai.profile claude`). Prefer this to changing `ai.provider`: the plain `[ai]` section's
model and endpoint belong to `ai.provider`, and `roles/git_ai` rewrites them for Ollama.
`-P none` ignores `ai.profile` for one run and uses plain `[ai]`.

Provider-bound keys (`model`, `endpoint`, `apiKey*`, `command*`, `allowEgress`) come
from a profile only when it is for the provider in use, and from `[ai]` only when
`ai.provider` names it. So `git ai --provider ollama` with a default `claude` profile
uses the Ollama model, not `claude-sonnet-5-5`, and a profile's `allowEgress` never
lets a different provider send the diff off-host. `[ai] allowEgress` is the global
opt-in and covers every provider.

```ini
[ai]
	model = qwen38-27b-text-32k:latest      # provider defaults to ollama
[ai "lmstudio"]
	provider = lmstudio                     # model optional: first loaded model is used
[ai "claude"]
	provider = gateway
	model = claude-sonnet-5-5
[ai "anthropic"]
	provider = anthropic
	model = claude-haiku-5-5
	apiKeyCmd = secret-tool lookup service anthropic
	allowEgress = true
[ai "codex"]
	provider = codex
	allowEgress = true
[ai "copilot"]
	provider = copilot
	allowEgress = true
```

```sh
git ai -P lmstudio -n      # print the message only
git ai -P claude           # through the gateway
git ai --check -P codex    # show what would be used and whether it answers
```

API keys are read from `ai.apiKeyCmd`, `ai.apiKeyFile` or an environment variable
(`ai.apiKeyEnv`, default `OPENAI_API_KEY` / `ANTHROPIC_API_KEY`), never from git config,
and reach curl through a 0600 header file, not argv. The CLI providers run in an empty
temporary directory; `claude-code` runs with no tools and no session saved.

## Status

- ollama, openai/lmstudio/gateway, anthropic, claude-code, codex, copilot, command:
  tested against a mock HTTP server and mock CLIs (request shape, headers, egress guard,
  profile isolation, commit path), 5 Dec 2026.
- Real backends tested 5 Dec 2026: Ollama (`granite4:latest`) and the `claude` CLI.
  LM Studio, the gateway, the Anthropic API, `codex` and `copilot` are **untested against
  the real thing** (not running or not installed here).
- Earlier: 404 path confirmed on quantum 2026-10-17; role tested in a scratch HOME with
  ansible-core + community.general 13.5.0. The role still installs an Ollama-only
  `[ai]` section; it does not write profiles yet.

## Licence

MIT; see [LICENSE](LICENSE).
