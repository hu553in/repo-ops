#!/usr/bin/env bash
set -euo pipefail
options=(--rm --network none)
if [[ -n "${SMOKE_SECCOMP_PROFILE:-}" ]]; then
  options+=(--security-opt "seccomp=./$SMOKE_SECCOMP_PROFILE")
fi
docker run "${options[@]}" \
  --entrypoint /bin/sh \
  "$IMAGE_REF" \
  -ec "$SMOKE_COMMAND"
