#!/usr/bin/env bash
set -euo pipefail
: "${HOMEBREW_GITHUB_API_TOKEN:?Set the token input}"
brew tap hu553in/tap
brew trust --cask "$CASK"
directory="$(mktemp -d "$RUNNER_TEMP/homebrew-proposals.XXXXXX")"
echo "directory=$directory" >>"$GITHUB_OUTPUT"
brew bump --cask --write-pr-to="$directory" "$CASK"
