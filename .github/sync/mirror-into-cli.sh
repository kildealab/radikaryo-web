#!/usr/bin/env bash
# Replaces the website folder of the CLI repository with the committed files of
# the website repository, commits the result (only if something changed) and
# pushes it. Used by the sync-to-cli workflow.
#   usage: mirror-into-cli.sh <website checkout> <CLI checkout>
#   needs: SOURCE_SHA, SOURCE_REPO, CLI_BRANCH, TARGET_DIR in the environment
set -euo pipefail

WEB=$(cd "$1" && pwd)
CLI=$(cd "$2" && pwd)

# Rebuild the target folder from scratch so deletions and renames carry over.
# git archive only exports committed files, so untracked files such as .env
# can never be copied.
rm -rf "${CLI:?}/${TARGET_DIR:?}"
mkdir -p "$CLI/$TARGET_DIR"
git -C "$WEB" archive --format=tar "$SOURCE_SHA" | tar -x -C "$CLI/$TARGET_DIR"
rm -rf "$CLI/$TARGET_DIR/.github"   # workflows and sync scripts stay in the website repo

cd "$CLI"
git add -A -- "$TARGET_DIR"
if git diff --cached --quiet; then
  echo "The CLI copy is already up to date; nothing to commit."
  exit 0
fi

# Credit the commit to the author of the website commit.
git config user.name  "$(git -C "$WEB" log -1 --format=%an "$SOURCE_SHA")"
git config user.email "$(git -C "$WEB" log -1 --format=%ae "$SOURCE_SHA")"
SUBJECT=$(git -C "$WEB" log -1 --format=%s "$SOURCE_SHA")
git commit -q -m "Sync $TARGET_DIR: $SUBJECT" \
  -m "Copied from $SOURCE_REPO@$SOURCE_SHA" \
  -m "Website-Commit: $SOURCE_SHA"

# If the CLI branch moved while we worked, replay our commit on top and retry.
for attempt in 1 2 3; do
  if git push origin "HEAD:$CLI_BRANCH"; then
    echo "Pushed to $CLI_BRANCH."
    exit 0
  fi
  echo "Push rejected (attempt $attempt); rebasing on the latest $CLI_BRANCH."
  git pull --rebase -q origin "$CLI_BRANCH"
done
echo "Could not push after 3 attempts." >&2
exit 1
