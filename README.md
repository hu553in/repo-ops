# Repo ops

[![CI](https://github.com/hu553in/repo-ops/actions/workflows/ci.yml/badge.svg)](https://github.com/hu553in/repo-ops/actions/workflows/ci.yml)

Reusable GitHub Actions workflow, composite actions, and maintenance scripts for hu553in
repositories.

## Reusable workflow

[publish-docker.yml](.github/workflows/publish-docker.yml) builds, verifies, pushes, and optionally
attests a GHCR Docker image. Calling workflows invoke it directly from `main`. See the workflow file
for inputs, defaults, and the `digest` output.

- Required caller permissions: `attestations: write`, `contents: read`, `id-token: write`, and
  `packages: write` (GitHub checks declared job permissions statically, so all four are required
  even when `attest: false`).

The `publish` job builds the image locally, runs smoke tests and Trivy, pushes to GHCR, verifies
that the pushed layers match the local build, promotes `latest` only if the commit is still the
default branch head, and attests the digest. Set `attest: false` for private repositories where
GitHub artifact attestations are unavailable.

SHA tags identify the source commit and may be replaced by rerunning a build. Pin the image digest
(`@sha256:...`) for an immutable deployment.

`smoke-command` executes inside the image with its default user through `/bin/sh -ec` and
`--network none`. Pass `smoke-seccomp-profile` as a relative path in the caller checkout when the
command needs a seccomp profile. `no-cache-filters` rebuilds the listed Docker stages without cached
layers (for example `runner`) so runtime OS packages refresh on each build.

Keep `concurrency` in the calling workflow so reusable workflows do not cancel their parent run.

## Composite actions

Inputs and defaults are defined in each action's `action.yml`. Reference them as
`hu553in/repo-ops/.github/actions/<name>@main`.

| Action               | Purpose                                                                               |
| -------------------- | ------------------------------------------------------------------------------------- |
| `branch-head`        | Returns the current `sha` of the workflow branch                                      |
| `bump-homebrew-cask` | Prepares a cask update and calls `publish-homebrew`                                   |
| `lint-docker`        | Runs Hadolint (ignoring `DL3008`, failing on warnings) and BuildKit Dockerfile checks |
| `publish-homebrew`   | Opens signed bump pull requests in `hu553in/homebrew-tap` from `brew bump` proposals  |
| `release-notes`      | Generates notes from commits since the previous version tag using `git-cliff`         |
| `scan-docker`        | Fails on fixable `HIGH` or `CRITICAL` vulnerabilities with Trivy                      |
| `setup-tools`        | Downloads and SHA-256 verifies pinned check tools on Linux and macOS runners          |
| `verify-docker`      | Runs an optional smoke test without network access, then `scan-docker`                |

Action notes:

- `branch-head`: compare the returned `sha` with `github.sha` before updating shared outputs.
- `bump-homebrew-cask`: for `vX.Y.Z` tags, rejects proposals older than the release. If Homebrew
  skips an outdated cask, the tap must already have an open pull request for that version or a newer
  one.
- `bump-homebrew-cask` and `publish-homebrew`: `token` needs **Contents** and **Pull requests**
  write access on `hu553in/homebrew-tap`.
- `release-notes`: requires `fetch-depth: 0`; ignores floating tags like `v1`; skips a final commit
  whose entire message is `chore(release): <tag>`; fails if no changes remain. Pass its `changelog`
  output to `softprops/action-gh-release` as `body_path`.
- `setup-tools`: `actionlint` and `shellcheck` default to `'true'`; all other tools default to
  `'false'`. Pinned versions and checksums live in
  [setup-tools.sh](.github/actions/setup-tools/setup-tools.sh).

## Repository maintenance

The shell helpers in `scripts/` manage repository settings and GitHub metadata. Both require `jq`
and an authenticated `gh` CLI for live updates:

- [common-repos-config.sh](scripts/common-repos-config.sh) standardizes repository settings,
  protection rulesets, watching, and starring.
- [common-repos-metadata.sh](scripts/common-repos-metadata.sh) syncs descriptions, homepages, and
  topics from `repos-metadata.json` and `reserve-repos.json`. Pass `--validate-only` for an offline
  check of both manifests.

Notable rules enforced by `common-repos-config.sh` (see the script for the full set):

- Stars and watches every processed repository for the authenticated user.
- On public repositories, allows only the authenticated user to update, delete, or force-push
  `main`, and requires signed commits and linear history on `main` for everyone.
- On public repositories, restricts creating `v*` tags to the authenticated user and keeps them
  immutable, except floating major tags (`v1`, `v2`, ...) on `ascii-profile-card`.
- Enables **Allow GitHub Actions to create and approve pull requests** only on `homebrew-tap`.
- Reports public-only, plan-gated, or read-only operations on private and archived repositories as
  skipped.
- Treats repositories in `reserve-repos.json` as inactive backups: metadata stays empty, and issues,
  pull requests, dependency alerts, and Actions are disabled until moved back to
  `repos-metadata.json`.

```bash
./scripts/common-repos-config.sh
REPOS="hu553in/repo-ops hu553in/personal-website" ./scripts/common-repos-config.sh
./scripts/common-repos-metadata.sh --validate-only
./scripts/common-repos-metadata.sh
```

## Development

Requires Make, Git, Node.js, Bun, `git-cliff` (pinned in
[release-notes/action.yml](.github/actions/release-notes/action.yml)), `jq`, `lefthook`,
`actionlint`, `action-validator`, `shfmt`, and `shellcheck`.

```bash
make check
```

Run `make check-static` to skip action schema validation and Node tests. Append `-fix` to either
target to apply fixes first. For optional Git hooks, install Cocogitto (`cog`) and run
`lefthook install`.

## License

[MIT](LICENSE)
