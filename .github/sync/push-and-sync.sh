#!/usr/bin/env bash
# Pushes the website repository, waits for the GitHub Action to copy the pushed
# commit into the CLI repository, then fast-forwards the local CLI clone so it
# matches GitHub. Changes nothing in the CLI clone if it has uncommitted edits
# or local commits that are not on GitHub.
#   usage (from the website repo):  git pushsync   [any git push arguments]
#   setup: see SETUP.md (alias + radikaryo.cliPath)
set -euo pipefail

CLI_DIR=$(git config --get radikaryo.cliPath || true)
CLI_BRANCH=$(git config --get radikaryo.cliBranch || echo main)
TIMEOUT=${SYNC_TIMEOUT:-300}   # seconds to wait for the Action

if [ -z "$CLI_DIR" ] || [ ! -d "$CLI_DIR/.git" ]; then
  echo "Set the CLI clone path first:  git config radikaryo.cliPath /path/to/RadiKaryo" >&2
  exit 1
fi
CLI_DIR=${CLI_DIR/#\~/$HOME}

git push "$@"
SHA=$(git rev-parse HEAD)
echo "Waiting for GitHub to copy ${SHA:0:7} into the CLI repository (up to ${TIMEOUT}s)..."

# The Action writes "Website-Commit: <sha>" into its commit message; watch for it.
deadline=$(( $(date +%s) + TIMEOUT ))
found=no
while [ "$(date +%s)" -lt "$deadline" ]; do
  git -C "$CLI_DIR" fetch -q origin "$CLI_BRANCH"
  if git -C "$CLI_DIR" log -20 --format=%B FETCH_HEAD | grep -q "Website-Commit: $SHA"; then
    found=yes; break
  fi
  sleep 10
done

if [ "$found" = no ]; then
  echo "No sync commit appeared. Either nothing in the website changed, or the Action"
  echo "failed or is still running: check the Actions tab of RadiKaryo-web on GitHub,"
  echo "then run 'git pull' in $CLI_DIR."
  exit 0
fi

if [ -n "$(git -C "$CLI_DIR" status --porcelain)" ]; then
  echo "Synced on GitHub, but $CLI_DIR has uncommitted changes, so it was left alone."
  echo "Commit or stash them, then run 'git pull' there."
  exit 0
fi
if [ "$(git -C "$CLI_DIR" rev-parse --abbrev-ref HEAD)" != "$CLI_BRANCH" ]; then
  echo "Synced on GitHub, but $CLI_DIR is not on $CLI_BRANCH, so it was left alone."
  exit 0
fi
if git -C "$CLI_DIR" merge -q --ff-only FETCH_HEAD; then
  echo "Local CLI clone updated: $CLI_DIR"
else
  echo "Synced on GitHub, but $CLI_DIR has local commits not on GitHub."
  echo "Run 'git pull --rebase' there to combine them."
fi

