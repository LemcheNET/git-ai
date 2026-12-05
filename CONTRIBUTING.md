# Contributing to git-ai

Thank you for helping. `git ai` runs inside other people's repositories and is installed from the
LemcheNET apt repository, so git-ai is treated as supply-chain software: every change is reviewed,
signed, certified and checked before it reaches `main`, and nothing reaches a release without the
same checks.

**Security problems are not issues.** Report them privately as described in
[SECURITY.md](SECURITY.md).

For anything larger than a fix, open an issue first, so we can agree on the approach before you
spend time on it.

## Set up once

1. **Sign your commits.** `main` accepts only signed commits. An SSH key works; see
   [Set up commit signing](https://github.com/LemcheNET/git-dco#set-up-commit-signing) in the
   git-dco README. GitHub must show your commits as **Verified**.
2. **Sign off your commits** with `git commit -s`. The `Signed-off-by:` line certifies the
   [Developer Certificate of Origin](https://developercertificate.org/): that you wrote the change
   or have the right to submit it under this repository's MIT licence. If an AI assistant helped,
   you have reviewed what it wrote and take responsibility for it; pull requests opened by an agent
   or a bot are certified by a maintainer with `git dco <pr>`.
3. Install `shellcheck`. The tests need nothing else beyond what the script needs.

## Make the change

- Keep `git-ai-commit` one self-contained bash file that runs on **bash 3.2** (macOS `/bin/bash`) and
  with BSD tools: no `declare -A`, `${var,,}`, `mapfile`, `readarray` or GNU-only flags.
- No new runtime dependency without an issue first: every one becomes a `Depends:` of the `.deb`.
- Add or change a test in `test/test-git-ai-commit.sh (and its mock HTTP server, test/mock_server.py)` for every behaviour you change.
- Update `README.md` in the same pull request. In its **Status** section, say what you tested, how
  and when, and mark what you did not test as untested.

What must stay true in git-ai:

- **Nothing leaves the machine unless the user allowed it.** A provider that sends the diff
  off-host must be refused until `ai.allowEgress` or `--allow-egress` says otherwise, and print a
  warning when it is allowed. Keep the egress tests passing, and add one for a new provider.
- **API keys never come from git config,** and never reach a command line: keep them in
  `ai.apiKeyCmd`, `ai.apiKeyFile` or an environment variable, and pass them to curl through the
  0600 header file.
- **Provider-bound keys stay bound:** a profile's `model`, `endpoint`, `apiKey*`, `command*` and
  `allowEgress` apply only to the provider they were set for.
- The message is a draft: `git ai` opens it in `$EDITOR` unless the user passed `-y`.

Run the same checks as CI before you push:

```sh
make test        # the offline tests, then shellcheck
make deb         # optional: build the .deb (needs nfpm)
```

## Open the pull request

Push a branch and open a pull request to `main`. It can merge when:

| Check | What it runs |
| :-- | :-- |
| `dco` | every commit has a `Signed-off-by:` line |
| `test`, `test (macOS, bash 3.2)` | `make test` on Ubuntu, the tests and `make install` / `make uninstall` on macOS |
| `Build and smoke-test .deb` | builds the package, installs it with apt, runs `git ai -h` through git, purges it |
| `dependency-review` | no new dependency with a known vulnerability or a non-open-source licence |
| CodeQL: `analyze (actions)`, `analyze (python)` | code scanning, no new error or high-severity alert |
| SonarQube Cloud | the quality gate on new code |

The branch rules also require signed commits, a linear history (squash or rebase, no merge
commits) and resolved conversations.

Forgot a sign-off? `git rebase --signoff origin/main && git push --force-with-lease`.

## Workflows and dependencies

- Every action is pinned to a full commit SHA with its version in a comment
  (`uses: actions/checkout@<sha> # v7.0.1`); the repository refuses unpinned actions. Dependabot
  proposes updates weekly.
- Give a workflow the least permissions it needs, at job level. Only the `Publish release` job
  may write, and it runs nothing but pinned GitHub actions and `gh`.
- A tool a workflow downloads is pinned to a version and checked against its sha256, like nfpm in
  `release.yml`.

## Releasing (maintainers)

Raise `VERSION` in a pull request. When it reaches `main`, the `Release` workflow builds the
`.deb`, attests its build provenance, creates the immutable release `v<VERSION>` and adds it to the
apt repository. Release tags cannot be moved or deleted. [SECURITY.md](SECURITY.md) explains how to
verify a release.
