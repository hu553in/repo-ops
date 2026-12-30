#!/usr/bin/env bash
set -euo pipefail
: "${HOMEBREW_GITHUB_API_TOKEN:?Set the token input}"
brew tap hu553in/tap
brew trust --cask "$CASK"
brew bump --no-fork --open-pr --cask "$CASK"
