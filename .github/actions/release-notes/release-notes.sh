#!/usr/bin/env bash
set -euo pipefail
tag="${INPUT_TAG:-}"
if [[ -z "$tag" && "${GITHUB_REF_TYPE:-}" == "tag" ]]; then
  tag="${GITHUB_REF_NAME:-}"
fi
if [[ -n "$tag" ]]; then
  semver_tag_regex='^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?(\+[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$'
  if [[ ! "$tag" =~ $semver_tag_regex ]]; then
    echo "::error::Invalid release tag '$tag': expected a semver tag matching $semver_tag_regex."
    exit 1
  fi
fi

# Keep tags on merge commits visible as release boundaries.
# Count the tagged release after the empty unreleased range.
bun "$GITHUB_ACTION_PATH/node_modules/.bin/conventional-changelog" \
  --config "$GITHUB_ACTION_PATH/changelog.mjs" \
  --preset conventionalcommits \
  --tag-prefix v \
  --release-count 2 \
  --infile /dev/null \
  --outfile "$RUNNER_TEMP/release-notes.md"
if [[ ! -s "$RUNNER_TEMP/release-notes.md" ]]; then
  echo "::error::No release notes were generated. Check for conflicting tags on the release commit."
  exit 1
fi

if [[ -n "$tag" ]]; then
  expected_version="${tag#v}"
  first_heading="$(awk '/^##? / { sub(/\r$/, ""); print; exit }' "$RUNNER_TEMP/release-notes.md")"
  if [[ "$first_heading" == "## "* ]]; then
    heading_body="${first_heading#\#\# }"
  elif [[ "$first_heading" == "# "* ]]; then
    heading_body="${first_heading#\# }"
  else
    heading_body=""
  fi
  case "$heading_body" in
  "[$expected_version]("* | "$expected_version" | "$expected_version "*) ;;
  *)
    echo "::error::Generated release notes heading '${first_heading:-<none>}' does not match expected tag '$tag'."
    exit 1
    ;;
  esac
fi

echo "changelog=$RUNNER_TEMP/release-notes.md" >>"$GITHUB_OUTPUT"
