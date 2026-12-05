# Security policy

git-ai is a git extension that people install from the
[LemcheNET apt repository](https://products.lemche.net/#apt) or from this repository, and run inside
their own repositories. A flaw in it can reach every repository it is used in, so it is treated as
supply-chain software.

## Reporting a vulnerability

Report it privately through
[GitHub's private vulnerability reporting](https://github.com/LemcheNET/git-ai/security/advisories/new),
not in a public issue or pull request. You will get an answer within a week. Fixes are released as
a new version, with a GitHub security advisory.

## Supported versions

Only the latest release gets fixes.

## Verifying a release

Every `.deb` comes from the `Release` workflow on `main`, never from a laptop:

- the release is immutable: its tag and files cannot be changed after it is published;
- the `.deb` has a build provenance attestation, which you can check with the GitHub CLI (2.49 or later):

  ```sh
  gh release download <tag> --repo LemcheNET/git-ai --pattern '*.deb'
  gh attestation verify git-ai_*_all.deb --repo LemcheNET/git-ai
  ```

- `SHA256SUMS` in each release lists the checksums;
- the apt repository is signed; `apt` checks the signature against the key the
  `lemchenet-archive-keyring` package installs.

## How the repository is protected

- `main` takes changes only through pull requests, with signed commits that carry a DCO sign-off,
  a linear history, and passing tests, package build, CodeQL, dependency review and SonarQube Cloud
  checks. Release tags `v*` cannot be moved or deleted.
- Secret scanning with push protection, Dependabot alerts and security updates, and weekly
  Dependabot updates of the pinned actions.
- Every action is pinned to a commit SHA, and workflow tokens are read-only unless a job needs
  more. Only the job that publishes the release can write.
- [OpenSSF Scorecard](https://scorecard.dev/viewer/?uri=github.com/LemcheNET/git-ai) and
  [SonarQube Cloud](https://sonarcloud.io/project/overview?id=LemcheNET_git-ai) check the repository
  continuously.
