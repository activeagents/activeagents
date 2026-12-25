#!/usr/bin/env bash
# Run from a reviewed revision after checking the production host's egress ACL.
# Send only tracked runtime sources, never a worktree, git config or app secrets.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
project=$(jq -er .project terraform/environments/production/sandbox.json)
case "$project" in
  active-agents-platform|activeagents-staging) echo "Expected the dedicated production sandbox project" >&2; exit 1 ;;
esac

git archive --format=tar HEAD scripts/build-app-runtime-image.sh scripts/incus/cleanup-sandboxes.sh docker/sandbox/app-runtime |
  gcloud compute ssh incus-host-production --project="$project" --zone=us-central1-a --tunnel-through-iap \
    --ssh-flag=-T --command='set -eu
      sudo test -f /var/lib/incus/.activeagents-initialized
      work=$(mktemp -d)
      trap '\''rm -rf -- "$work"'\'' EXIT
      tar -xf - -C "$work"
      sudo bash "$work/scripts/build-app-runtime-image.sh"'
