# Repo ops

[![CI](https://github.com/hu553in/repo-ops/actions/workflows/ci.yml/badge.svg)](https://github.com/hu553in/repo-ops/actions/workflows/ci.yml)

Reusable GitHub Actions workflow, composite actions, and maintenance scripts for hu553in
repositories.

## Reusable workflow

`.github/workflows/publish-docker.yml` builds, verifies, pushes, and optionally attests a GHCR
Docker image. Calling workflows invoke it directly from `main`.

- Required input: `image` (an image name without a tag).
- Required caller permissions: `attestations: write`, `contents: read`, `id-token: write`, and
  `packages: write` (GitHub checks declared job permissions statically, so all four are required
  even when `attest: false`).
- Optional inputs: `file` (default: `Dockerfile`), `no-cache-filters` (default: empty),
  `smoke-command` (default: empty), `smoke-seccomp-profile` (default: empty), and `attest` (default:
  `true`).
- Output: `digest` of the pushed image.

The `publish` job builds the image locally first, runs `verify-docker` with `prune-cache: 'false'`
so BuildKit retains the scanned layers, and pushes to GHCR only after smoke tests and the Trivy scan
pass. After pushing, it pulls the pushed digest and verifies that its layers match the verified
local build before tagging `latest` or attesting. It promotes the digest to `latest` only if the
commit is still the default branch head. Set `attest: false` for private repositories where GitHub
artifact attestations are unavailable.

SHA tags identify the source commit and may be replaced by rerunning a build. Pin the image digest
(`@sha256:...`) for an immutable deployment.

Set `smoke-command` to run a command inside the image before scanning, for example
`/app/.venv/bin/python --version`. It executes with the image's default user through `/bin/sh -ec`
and `--network none`. If the command needs a seccomp profile, pass its relative path in the caller
checkout as `smoke-seccomp-profile`.

Set `no-cache-filters` to a comma-separated list of Docker stages to rebuild without cached layers,
such as `runner`, so runtime OS packages refresh on each build.

Keep `concurrency` in the calling workflow so reusable workflows do not cancel their parent run.

## Composite actions

Workflows can reuse these composite actions:

- `hu553in/repo-ops/.github/actions/branch-head@main` returns the current `sha` of the workflow
  branch. Compare it with `github.sha` before updating shared outputs.
- `hu553in/repo-ops/.github/actions/bump-homebrew-cask@main` requires `cask` (for example
  `hu553in/tap/no-sleep`) and `token`. It prepares the cask update and calls `publish-homebrew`. For
  `vX.Y.Z` tags, it rejects proposals older than the release. If Homebrew skips an outdated cask,
  the tap must have an open pull request for that version or a newer one.
- `hu553in/repo-ops/.github/actions/lint-docker@main` runs Hadolint (ignoring `DL3008`, failing on
  warnings) and BuildKit Dockerfile checks (`call: check`). Optional inputs: `file` (default:
  `Dockerfile`) and `context` (default: `.`).
- `hu553in/repo-ops/.github/actions/publish-homebrew@main` reads `brew bump --write-pr-to` proposals
  from `directory`, opens pull requests with GitHub-signed commits, and assigns open `bump-*` pull
  requests to the tap owner. The commit and pull request share a title such as
  `feat: add garrote v0.1.0` for a new file or `chore: bump gitidk to 0.1.1` for an update. The
  optional `cask` enables the release check described above and requires Homebrew with the tap
  installed. Both actions require a `token` with **Contents** and **Pull requests** write access to
  `hu553in/homebrew-tap`.
- `hu553in/repo-ops/.github/actions/release-notes@main` lists commit subjects and links since the
  previous reachable version tag, including merges. It installs `git-cliff` and uses its built-in
  `unconventional` preset to group the commits. Commits the preset skips appear under
  `Other (unconventional)`. The action ignores floating tags like `v1` and skips a final commit
  whose entire message is `chore(release): <tag>`. The first release includes the full history.
  Check out the release tag with `fetch-depth: 0`. The optional `tag` input defaults to
  `github.ref_name` on tag runs. The action fails if the supplied tag is not a `v`-prefixed semantic
  version at `HEAD` or no changes remain. Pass the `changelog` output, the path to
  `release-notes.md`, to `softprops/action-gh-release` as `body_path`.
- `hu553in/repo-ops/.github/actions/scan-docker@main` requires `image-ref` and runs a blocking Trivy
  vulnerability scan (`HIGH,CRITICAL`, `--ignore-unfixed`) using the caller's Trivy configuration.
- `hu553in/repo-ops/.github/actions/setup-tools@main` downloads and SHA-256 verifies pinned static
  binaries (`actionlint`, `clang-format`, `lefthook`, `shfmt`, and `shellcheck`; pinned versions
  live in `.github/actions/setup-tools/setup-tools.sh`) for Linux and macOS (`X64` and `ARM64`)
  runners and adds them to `GITHUB_PATH`. Optional inputs: `actionlint` (default: `'true'`),
  `clang-format` (default: `'false'`), `lefthook` (default: `'false'`), `shfmt` (default:
  `'false'`), and `shellcheck` (default: `'true'`).
- `hu553in/repo-ops/.github/actions/verify-docker@main` requires `image-ref`, optionally runs
  `smoke-command` (with optional `smoke-seccomp-profile`) without network access, prunes BuildKit
  cache when `prune-cache` is `'true'` (default), and runs `scan-docker`.

## Repository maintenance

The shell helpers in `scripts/` manage repository configuration and GitHub metadata. Both require
`jq` and an authenticated `gh` CLI for live updates:

- `scripts/common-repos-config.sh` standardizes repository settings, protection rulesets, watching,
  and starring.
- `scripts/common-repos-metadata.sh` synchronizes repository descriptions, homepages, and topics
  against `repos-metadata.json` and `reserve-repos.json`. Pass `--validate-only` for an offline
  check of both manifests.

For every repository it processes, the config script subscribes the authenticated GitHub user to all
activity and stars the repository. On public repositories, the GitHub user running the config script
can update, delete, and force-push `main`; other users cannot. Linear history and signed commits are
required on `main` for everyone.

The config script sets squash merges to use the pull request title with a blank commit body, sets
Actions artifact and log retention to 14 days, and sets default `GITHUB_TOKEN` permissions to `read`
(jobs can request additional permissions). **Allow GitHub Actions to create and approve pull
requests** is enabled for `homebrew-tap` and disabled for other repositories. On active public
repositories, fork pull request workflows require approval for all external contributors.

On active repositories, the config script enables dependency alerts and disables Dependabot security
updates (`automated-security-fixes`).

Exact `vX.Y.Z` tags remain immutable. For `ascii-profile-card`, floating major tags such as `v1` and
`v2` are excluded from tag restrictions so its release workflow can move them to the latest
compatible releases.

```bash
./scripts/common-repos-config.sh
REPOS="hu553in/repo-ops hu553in/personal-website" ./scripts/common-repos-config.sh
./scripts/common-repos-metadata.sh --validate-only
./scripts/common-repos-metadata.sh
```

Public-only or plan-gated operations are reported as skipped for private repositories. Archived
repositories are read-only: the config script applies immutable releases, repository watching and
starring, GitHub Actions, workflow permissions, and secret scanning on them, and reports push
protection and other writable steps as skipped.

Reserve repositories are inactive backups listed in `reserve-repos.json` instead of
`repos-metadata.json`; their description, homepage, and topics stay empty. The config script
disables their issues, pull requests, dependency alerts (and, on private repositories, the
dependency graph), and GitHub Actions, and leaves their merge settings, workflow permissions,
artifact and log retention, and fork pull request approval unchanged. On public reserve repositories
it also disables private vulnerability reporting. Other settings and protections match active
repositories.

Moving a repository from `reserve-repos.json` back to `repos-metadata.json` restores the active
settings on the next config script run.

## Development

Requires Make, Git, Node.js, Bun, `git-cliff` 2.14.2, `jq`, `lefthook`, `actionlint`, `cog`,
`shfmt`, and `shellcheck`.

```bash
lefthook install
make check
```

Run `make check-fix` to apply supported fixes before the full check. Use `make check-static` or
`make check-static-fix` to skip action schema validation and the release notes and Homebrew tests.

## License

[MIT](LICENSE)
