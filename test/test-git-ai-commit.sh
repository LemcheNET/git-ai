#!/usr/bin/env bash
# Offline tests for git-ai-commit: a mock HTTP server stands in for Ollama, OpenAI-
# compatible servers and the Anthropic API; mock claude, codex and copilot CLIs log
# their arguments. Everything runs in a scratch HOME and git config.
# SPDX-License-Identifier: MIT
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
script=$here/../git-ai-commit
for b in git curl jq perl python3; do command -v "$b" >/dev/null || { echo "missing: $b"; exit 1; }; done

work=$(mktemp -d)
srv=
cleanup() { [[ -n $srv ]] && kill "$srv" 2>/dev/null; rm -rf "$work"; }
trap cleanup EXIT

port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 "$here/mock_server.py" "$port" "$work/req.log" & srv=$!
E=http://127.0.0.1:$port
for _ in $(seq 50); do curl -s --noproxy '*' "$E/api/tags" >/dev/null && break; sleep 0.1; done
: >"$work/req.log"

# Mock CLIs: log argv (one argument per line), cwd and stdin size; answer one line.
mkdir -p "$work/bin" "$work/home"
for c in claude codex copilot; do
  cat >"$work/bin/$c" <<EOF
#!/usr/bin/env bash
{ echo "== $c"; printf 'arg:%s\n' "\$@"; echo "cwd:\$PWD"; echo "stdin:\$(wc -c)"; } >>"$work/cli.log"
if [[ $c == codex ]]; then
  while ((\$#)); do [[ \$1 == -o ]] && echo "chore: subject from codex" >"\$2"; shift; done
  echo "codex progress noise"
else
  echo "chore: subject from $c"
fi
EOF
  chmod +x "$work/bin/$c"
done

export HOME=$work/home GIT_CONFIG_GLOBAL=$work/gitconfig GIT_CONFIG_NOSYSTEM=1 PATH=$work/bin:$PATH
unset ANTHROPIC_API_KEY OPENAI_API_KEY
: >"$GIT_CONFIG_GLOBAL"
gc() { git config --global "$@"; }

repo=$work/repo
git init -q "$repo" && cd "$repo" || exit 1
git config user.name test && git config user.email test@example.invalid && git config commit.gpgsign false
printf 'def add(a, b):\n    return a + b\n' >calc.py && git add calc.py

pass=0 fail=0
ok()  { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL %s\n%s\n' "$1" "$(sed 's/^/     | /' <<<"$out")"; }
# shellcheck disable=SC2034  # out and rc are read by the eval in check()
run() { : >"$work/req.log"; : >"$work/cli.log"; out=$("$script" "$@" 2>&1); rc=$?; }
last_req() { tail -n1 "$work/req.log"; }
# check NAME CONDITION...: CONDITION is evaluated after run
check() { local name=$1; shift; if eval "$*"; then ok "$name"; else bad "$name"; fi; }

gc ai.endpoint "$E"; gc ai.model m1:latest

# --- ollama --------------------------------------------------------------------------
run -n
check "ollama: message drafted, <think> and fences stripped" \
  '((rc == 0)) && [[ $(head -n1 <<<"$out" | tail -n1) == *"asking ollama (m1:latest)"* ]] && grep -qx "feat: subject from /api/chat" <<<"$out" && ! grep -q "think\|\`\`\`" <<<"$out"'
check "ollama: request sets model, think:false and num_ctx" \
  '[[ $(last_req | jq -r "[.path,.body.model,.body.think,.body.options.num_ctx]|join(\" \")") == "/api/chat m1:latest false 16384" ]]'

run --check
check "ollama: --check passes and finds the model" '((rc == 0)) && grep -q "model m1:latest is available" <<<"$out" && grep -q "egress    on-host" <<<"$out"'

run -n -m big:cloud
check "ollama: a :cloud model is refused" '((rc == 1)) && grep -q "Ollama cloud model big:cloud" <<<"$out" && [[ ! -s $work/req.log ]]'

run -n -m missing
check "ollama: HTTP 404 lists the pulled models" '((rc == 1)) && grep -q "HTTP 404: model not found" <<<"$out" && grep -qx "m1:latest" <<<"$out"'

gc --unset ai.model
run -n
check "ollama: no model set names the fix and lists models" '((rc == 1)) && grep -q "no model set" <<<"$out" && grep -qx "m1:latest" <<<"$out"'
gc ai.model m1:latest

# --- openai-compatible -----------------------------------------------------------------
gc ai.lm.provider lmstudio; gc ai.lm.endpoint "$E/v1"
run -n -P lm
check "lmstudio: picks the first loaded model, sends no auth" \
  '((rc == 0)) && grep -q "asking lmstudio (loaded-model)" <<<"$out" && [[ $(last_req | jq -r "[.path,.body.model,.auth]|join(\" \")") == "/v1/chat/completions loaded-model " ]]'

gc ai.gw.provider gateway; gc ai.gw.endpoint "$E/v1"; gc ai.gw.model claude-sonnet-5-5; gc ai.gw.apiKeyCmd 'echo sekrit'
run -n -P gw
check "gateway: apiKeyCmd becomes a Bearer header" '((rc == 0)) && [[ $(last_req | jq -r .auth) == "Bearer sekrit" ]]'
run --check -P gw
check "gateway: an unlisted model is info, not a failure" '((rc == 0)) && grep -q "^info .*not listed" <<<"$out"'

gc ai.leak.provider openai; gc ai.leak.endpoint "$E/v1"; gc ai.leak.apiKey plain
run -n -P leak
check "a plaintext ai.apiKey is refused" '((rc == 1)) && grep -q "ai.apiKey is not read" <<<"$out"'

# --- openvino (OVMS, e.g. on an Intel NPU) -----------------------------------------------
gc ai.ov.provider openvino; gc ai.ov.endpoint "$E/v3"
seq 1 3000 >big.txt && git add big.txt
run -n -P ov
check "openvino: /v3/chat/completions, model from /v1/config, thinking off, 6000-char diff" \
  '((rc == 0)) && grep -q "asking openvino (npu-model)" <<<"$out" && [[ $(last_req | jq -r "[.path,.body.model,.body.chat_template_kwargs.enable_thinking,(.body.messages[1].content|test(\"diff truncated\"))]|join(\" \")") == "/v3/chat/completions npu-model false true" ]]'
gc ai.maxChars 99999
run -n -P ov
check "openvino: ai.maxChars overrides the NPU default" '((rc == 0)) && [[ $(last_req | jq -r "(.body.messages[1].content|test(\"diff truncated\"))") == false ]]'
gc --unset ai.maxChars
git rm -q --cached big.txt && rm big.txt
run --check -P ov
check "openvino: --check lists models through /v1/config" '((rc == 0)) && grep -q "1 models" <<<"$out" && grep -q "egress    on-host" <<<"$out"'
run -n -P ov -m toolong
check "openvino: HTTP 400 points at max_prompt_len and ai.maxChars" '((rc == 1)) && grep -q "max_prompt_len" <<<"$out" && grep -q "ai.maxChars (now 6000)" <<<"$out"'
run --check --provider openvino
check "openvino: default endpoint is 127.0.0.1:8000/v3, on-host" 'grep -qx "endpoint  http://127.0.0.1:8000/v3" <<<"$out" && grep -q "egress    on-host" <<<"$out"'

# --- anthropic ----------------------------------------------------------------------------
gc ai.anth.provider anthropic; gc ai.anth.endpoint "$E"
ANTHROPIC_API_KEY=ak run -n -P anth
check "anthropic: x-api-key, version header, system prompt, default model" \
  '((rc == 0)) && [[ $(last_req | jq -r "[.path,.xkey,.version,(.body.system|type),.body.model]|join(\" \")") == "/v1/messages ak 2023-06-01 string claude-haiku-5-5" ]] && grep -qx "feat: subject from /v1/messages" <<<"$out"'

gc ai.remote.provider anthropic
run -n -P remote --allow-egress
check "anthropic: a remote endpoint without a key is refused" '((rc == 1)) && grep -q "no Anthropic API key" <<<"$out"'
ANTHROPIC_API_KEY=ak run -n -P remote
check "anthropic: api.anthropic.com is off-host and refused by default" '((rc == 1)) && grep -q "off-host (endpoint https://api.anthropic.com)" <<<"$out"'

# --- CLI providers ----------------------------------------------------------------------------
run -n --provider claude-code
check "claude-code: refused without allowEgress" '((rc == 1)) && grep -q "Anthropic, via the claude CLI" <<<"$out" && [[ ! -s $work/cli.log ]]'

run -n --provider claude-code --allow-egress -m haiku
check "claude-code: warns, runs with no tools and a system prompt, outside the repo" \
  '((rc == 0)) && grep -q "WARNING: sending the staged diff off-host" <<<"$out" && grep -qx "chore: subject from claude" <<<"$out" && [[ $(grep -A1 -x "arg:--tools" "$work/cli.log" | tail -n1) == "arg:" ]] && grep -qx "arg:--system-prompt" "$work/cli.log" && grep -qx "arg:haiku" "$work/cli.log" && ! grep -q "cwd:$repo" "$work/cli.log"'

gc ai.allowEgress true
run -n --provider codex
check "codex: read-only sandbox, prompt on stdin, message from -o file" \
  '((rc == 0)) && grep -qx "chore: subject from codex" <<<"$out" && ! grep -q "progress noise" <<<"$out" && grep -qx "arg:read-only" "$work/cli.log" && grep -qx "arg:-" "$work/cli.log" && ! grep -qx "stdin:0" "$work/cli.log"'

run -n --provider copilot
check "copilot: -s -p with the prompt as an argument" \
  '((rc == 0)) && grep -qx "chore: subject from copilot" <<<"$out" && grep -qx "arg:-s" "$work/cli.log" && grep -qx "arg:-p" "$work/cli.log"'
gc --unset ai.allowEgress

gc ai.cmd.provider command; gc ai.cmd.model mm; gc ai.cmd.commandLocal true
# tr: BSD wc pads the count with spaces
gc ai.cmd.command 'echo "fix: from $GIT_AI_MODEL, $(wc -c <"$GIT_AI_SYSTEM_FILE" | tr -d " ") byte system prompt"'
run -n -P cmd
check "command: local command gets model and prompt files" '((rc == 0)) && grep -q "^fix: from mm, [0-9]* byte system prompt" <<<"$out"'

# --- profile precedence -------------------------------------------------------------------------
gc ai.profile gw
run -n
check "default profile is used by a plain git ai" '((rc == 0)) && grep -q "asking gateway (claude-sonnet-5-5)" <<<"$out"'
run -n --provider ollama
check "--provider ollama ignores the default profile's model" '((rc == 0)) && grep -q "asking ollama (m1:latest)" <<<"$out" && grep -q "profile gw is for gateway" <<<"$out"'
run -n -P none
check "-P none uses plain [ai]" '((rc == 0)) && grep -q "asking ollama (m1:latest)" <<<"$out"'
gc --unset ai.profile

gc ai.anth.allowEgress true
run -n -P anth --provider codex
check "a profile's allowEgress does not cover another provider" '((rc == 1)) && grep -q "OpenAI, via the codex CLI" <<<"$out"'

run -n -P nosuch
check "an unknown profile is refused" '((rc == 1)) && grep -q "no \[ai \"nosuch\"\] section" <<<"$out"'
run -n --provider bogus
check "an unknown provider is refused" '((rc == 1)) && grep -q "unknown provider" <<<"$out"'

# --- the commit itself ------------------------------------------------------------------------------
run -y
check "-y commits with the drafted message" \
  '((rc == 0)) && [[ $(git log -1 --format=%s) == "feat: subject from /api/chat" ]] && [[ $(git log -1 --format=%b) == *"Body for m1:latest"* ]]'
printf 'x\n' >>calc.py
run -n
check "nothing staged is refused" '((rc == 1)) && grep -q "nothing staged" <<<"$out"'

run -h
check "-h prints usage, without the SPDX line" '((rc == 0)) && grep -q "^Usage: git ai" <<<"$out" && ! grep -q SPDX <<<"$out"'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
((fail == 0))
