<img src="icons/git-ai.svg" alt="git-ai icon: a commit graph, a drafted message and a sparkle" width="96" align="right">

# git-ai

[![Release](https://github.com/LemcheNET/git-ai/actions/workflows/release.yml/badge.svg)](https://github.com/LemcheNET/git-ai/actions/workflows/release.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/LemcheNET/git-ai/badge)](https://scorecard.dev/viewer/?uri=github.com/LemcheNET/git-ai)
[![Quality Gate Status](https://sonarcloud.io/api/project_badges/measure?project=LemcheNET_git-ai&metric=alert_status)](https://sonarcloud.io/summary/new_code?id=LemcheNET_git-ai)

`git ai` drafts a commit message for the staged diff with an LLM and opens it in
`$EDITOR` before committing. The default is a **local** Ollama model; other
providers are opt-in, and nothing is sent off the machine unless you allow it.

| File | Purpose |
|---|---|
| `git-ai-commit` | the script, one self-contained bash file |
| `Makefile` | `make install`, `make check`, `make uninstall`, `make test` |
| `test/` | offline tests: a mock HTTP server for the APIs and mock CLIs |
| `.github/workflows/` | CI: tests, DCO sign-off, CodeQL, dependency review, OpenSSF Scorecard, and the release with the `.deb` |
| `SECURITY.md` | how to report a vulnerability, and how to verify a release |
| `CONTRIBUTING.md` | how to change this repository: sign-off, signed commits, tests, checks |
| `packaging/nfpm.yaml`, `VERSION` | the `.deb` package and its version |
| `icons/git-ai.svg` | the icon, also used on <https://products.lemche.net> |

## Install

### With apt

`git-ai` is in the [LemcheNET apt repository](https://products.lemche.net/#apt) (Debian, Ubuntu,
Kubuntu, KDE neon). Add the repository once, then install:

```sh
curl -fsSLo /tmp/lemchenet-archive-keyring.deb https://products.lemche.net/apt/lemchenet-archive-keyring.deb
sudo apt install /tmp/lemchenet-archive-keyring.deb
sudo apt update
sudo apt install git-ai
git config --global ai.model qwen2.5-coder:14b   # any model you have pulled in Ollama
git ai --check
```

The package installs `/usr/bin/git-ai-commit` and links `/usr/bin/git-ai` to it, so git runs it
as `git ai` without an alias, for every user. Your `[ai]` settings stay in your own git config.
git prefers `/usr/bin/git-ai` to an `alias.ai`, so once the package is installed, `git ai` runs
the packaged copy even where `make install` set the alias. To drop the old copy but keep your
settings: `rm ~/.local/bin/git-ai-commit && git config --global --unset alias.ai` (`make uninstall`
would also remove the settings). The `.deb` is also attached to each
[release](https://github.com/LemcheNET/git-ai/releases).

### From the checkout

Needs git, bash, curl, jq and perl. This is also the way to install on macOS. The script runs on the system `/bin/bash` (3.2) and BSD tools, and macOS 15 ships everything else. On older macOS, `brew install jq`.

```sh
make install MODEL=qwen2.5-coder:14b   # any model you have pulled in Ollama
git ai --check                         # what it will use, and whether it answers
```

`make install` copies `git-ai-commit` to `~/.local/bin` (`PREFIX=` to change),
sets `alias.ai` in your global git config, and with `MODEL=` sets `ai.model`. Then
stage something and run `git ai`. `make check` confirms the installed copy matches this
checkout; `make uninstall` removes the script, the alias and every `ai.*` setting.

```sh
git ai              # draft, then edit in $EDITOR before committing
git ai -n           # print the message only
git ai -y           # commit without opening the editor
git ai -- --amend   # anything after -- goes to git commit
```

## Providers

| `ai.provider` | Talks to | Default endpoint | Leaves the host? |
|---|---|---|---|
| `ollama` (default) | Ollama `/api/chat` | `http://127.0.0.1:11434` | no (`:cloud` models: yes) |
| `openai` | any OpenAI-compatible `/chat/completions`: llama.cpp, vLLM, OpenRouter, api.openai.com | `http://127.0.0.1:1234/v1` | only if the endpoint is not loopback |
| `lmstudio` | LM Studio (an `openai` preset) | `http://127.0.0.1:1234/v1` | no |
| `gateway` | a local LLM gateway (an `openai` preset) | `http://127.0.0.1:8080/v1` | not from this script; the gateway decides |
| `openvino` | OpenVINO Model Server on an Intel NPU, GPU or CPU (an `openai` preset) | `http://127.0.0.1:8000/v3` | no |
| `anthropic` | Claude Messages API | `https://api.anthropic.com` | yes |
| `claude-code` | the `claude` CLI, `claude -p`, using your Claude login | — | yes |
| `codex` | the OpenAI `codex` CLI, `codex exec`, using your ChatGPT/OpenAI login | — | yes |
| `copilot` | the GitHub Copilot CLI, `copilot -sp` | — | yes |
| `command` | `ai.command` via `sh -c`: prompt on stdin, message on stdout | — | yes, unless `ai.commandLocal=true` |

**Egress is refused by default.** Anything marked "yes" fails with an explanation until
`ai.allowEgress` is `true` (globally or in a profile) or you pass `--allow-egress` for one
run; it then prints a warning on every use. If you want cloud models without the script
sending raw diffs out, run a local gateway that decides what leaves (and can redact it)
and use `gateway`: the script then only ever talks to loopback.

## OpenVINO and the Intel NPU

`openvino` talks to [OpenVINO Model Server](https://github.com/openvinotoolkit/model_server)
(OVMS) through its OpenAI-compatible `/v3/chat/completions`. The device is chosen when OVMS
loads the model (`--target_device NPU`), not by this script, so the same provider covers
NPU, GPU and CPU. Without a model set, it uses the first one OVMS lists (`/v3/models`, or
`/v1/config` on older servers). It asks the model not to think (`enable_thinking: false`),
which only costs NPU time for a commit message.

The NPU caps the prompt at 1024 tokens unless OVMS is started with a larger
`--max_prompt_len`, so `openvino` sends at most 6000 diff characters by default (other
providers: 24000). Start OVMS with room for that. On a Core Ultra laptop, with rootless
Podman (your user must be in the group that owns `/dev/accel/accel0`, usually `render`):

```sh
mkdir -p ~/ovms_models
podman run --rm -d --name ovms-npu -p 127.0.0.1:8000:8000 \
  --device /dev/accel/accel0 --group-add keep-groups --security-opt label=disable \
  -v ~/ovms_models:/models:rw docker.io/openvino/model_server:latest \
  --source_model OpenVINO/Qwen2.5-7B-Instruct-int4-cw-ov --model_repository_path /models \
  --target_device NPU --max_prompt_len 4096 --rest_port 8000

git config --global ai.npu.provider openvino
git config --global ai.npu.model OpenVINO/Qwen2.5-7B-Instruct-int4-cw-ov
git ai --check -P npu
```

The first start compiles the model for the NPU, which takes a minute or two; later starts
load it from the cache in `~/ovms_models`. With 16 GB of RAM, use a 3B or 4B model
(`OpenVINO/Qwen2.5-3B-Instruct-int4-cw-ov`, `OpenVINO/Qwen3-4B-int4-cw-ov`). To start it at
login, put the same image, device, volume and arguments in a Quadlet
(`~/.config/containers/systemd/ovms-npu.container`, with `GroupAdd=keep-groups` and
`SecurityLabelDisable=true`). OVMS answers on both `/v1` and `/v3`; either works as `ai.endpoint`.

NPU models must be channel-wise INT4 (the `-int4-cw-ov` models on Hugging Face); others fail
to compile or fall back to the CPU. If a large diff fails with HTTP 400 or 500, the prompt is
over `max_prompt_len`: lower `ai.maxChars`, or restart OVMS with a larger `--max_prompt_len`
(each step up makes the NPU compile slower and use more memory). With room to spare, raise
`ai.maxChars`. Another port: `git config --global ai.npu.endpoint http://127.0.0.1:8001/v3`.

## Profiles

Each provider gets its own `[ai "name"]` section; pick one with `-P name`.

**Default provider:** set `ai.profile` to a profile name (`git config --global
ai.profile claude`). Prefer this to changing `ai.provider`: the plain `[ai]` section's
model and endpoint belong to `ai.provider`. `-P none` ignores `ai.profile` for one run
and uses plain `[ai]`.

Provider-bound keys (`model`, `endpoint`, `apiKey*`, `command*`, `allowEgress`) come
from a profile only when it is for the provider in use, and from `[ai]` only when
`ai.provider` names it. So `git ai --provider ollama` with a default `claude` profile
uses the Ollama model, not `claude-sonnet-5-5`, and a profile's `allowEgress` never
lets a different provider send the diff off-host. `[ai] allowEgress` is the global
opt-in and covers every provider.

```ini
[ai]
	model = qwen2.5-coder:14b               # provider defaults to ollama
	profile = ollama                        # the default profile
[ai "ollama"]
	provider = ollama                       # uses [ai]'s model and the default port
[ai "lmstudio"]
	provider = lmstudio                     # model optional: first loaded model is used
[ai "npu"]
	provider = openvino                     # OpenVINO Model Server, model on the NPU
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

The same configuration, set with `git config`. A profile's keys are `ai.<profile>.<key>`:

```sh
git config --global ai.model qwen2.5-coder:14b
git config --global ai.profile ollama

git config --global ai.ollama.provider ollama

git config --global ai.lmstudio.provider lmstudio

git config --global ai.npu.provider openvino

git config --global ai.claude.provider gateway
git config --global ai.claude.model claude-sonnet-5-5

git config --global ai.anthropic.provider anthropic
git config --global ai.anthropic.model claude-haiku-5-5
git config --global ai.anthropic.apiKeyCmd 'secret-tool lookup service anthropic'
git config --global ai.anthropic.allowEgress true

git config --global ai.codex.provider codex
git config --global ai.codex.allowEgress true

git config --global ai.copilot.provider copilot
git config --global ai.copilot.allowEgress true
```

Other common changes:

```sh
git config --global ai.profile claude                     # make claude the default profile
git config ai.profile lmstudio                            # in one repository only (no --global)
git config --global ai.endpoint http://127.0.0.1:11435    # Ollama on another port
git config --global ai.maxChars 48000                     # send more of a large diff
git config --global --unset ai.profile                    # back to plain [ai]
git config --global --remove-section 'ai.codex'           # drop a profile
git config --get-regexp '^ai\.'                           # list what is set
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

`git ai -h` lists every option and config key.

## Contributing and releasing

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to change this repository.

Raise `VERSION` in a pull request. When it reaches `main`, the `Release` workflow tests, builds
`git-ai_<VERSION>_all.deb` with nfpm, attests it, creates the release `v<VERSION>`, and asks
`LemcheNET/products.lemche.net` to add it to the apt repository (the nightly rebuild there catches
a failed request). On pull requests it only builds and smoke-tests the `.deb`. `make deb` builds the
same package locally (needs nfpm).

## Tests

`make test` runs `test/test-git-ai-commit.sh` against a mock HTTP server (Ollama,
OpenAI, OpenVINO Model Server and Anthropic shapes) and mock `claude`, `codex` and `copilot` CLIs, in a scratch
git config, so it needs no model, network or account. Then shellcheck. CI runs the same.

## Status

- Every provider is covered by the offline tests (request shape, headers, egress guard,
  profile precedence, commit path).
- macOS: the tests pass under bash 3.2 (the official `bash:3.2` image, 5 Dec 2026). CI runs
  them on a macOS runner with `/bin/bash`, then `make install` and `make uninstall` in a scratch `HOME`.
- `openvino` (5 Dec 2026): offline tests only, on bash 5 and in the `bash:3.2` image, against a
  mock that answers like OVMS (`/v3/chat/completions`, `/v1/config`, HTTP 400 for an over-long
  prompt). Not run against a real OVMS or an NPU.
- Real backends tested 5 Dec 2026: Ollama (`granite4:latest`) and the `claude` CLI.
  LM Studio, a gateway, OpenVINO Model Server (NPU or otherwise), the Anthropic API, `codex`
  and `copilot` are **untested against the real thing**.

## Licence

MIT; see [LICENSE](LICENSE).
