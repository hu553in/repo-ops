#!/usr/bin/env bash
set -euo pipefail
pull_requests="$(gh api --paginate "repos/$GH_REPO/pulls?state=open&per_page=100" \
  --jq '.[] | select(.head.ref | startswith("bump-")) | .number')"
while IFS= read -r pull_request; do
  [[ -z "$pull_request" ]] && continue
  gh pr edit "$pull_request" --add-assignee "${GH_REPO%%/*}"
done <<<"$pull_requests"
