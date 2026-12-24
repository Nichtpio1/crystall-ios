#!/usr/bin/env bash
# For the test build: puts a folder of pictures onto the branch mac-pictures (or mac-glass): mac/show.sh <folder> <token> [result]
set -e
FROM=$(cd "$1" && pwd) B=mac-${SHOW:-pictures} URL="https://x-access-token:$2@github.com/$GITHUB_REPOSITORY"
cd "$(mktemp -d)"
git clone -q --depth 1 -b $B "$URL" out || { git init -q -b $B out; git -C out remote add origin "$URL"; }
cd out; rm -rf ./*; cp -R "$FROM"/* . 2>/dev/null || true
echo "$GITHUB_SHA ${3:-done}" > state.txt
git add -A
git -c user.name=github-actions -c user.email=41898282+github-actions[bot]@users.noreply.github.com commit -qm "Pictures of ${GITHUB_SHA::8}"
git push -q origin HEAD:refs/heads/$B
