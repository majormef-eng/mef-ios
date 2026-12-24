#!/usr/bin/env bash
# sends the code and waits for the cloud build's report: bash ci.sh "what changed"
cd "$(dirname "$0")"
if [ -n "$1" ]; then git add -A; git commit -q -m "$1

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"; git push -q; fi
for i in $(seq 1 ${WAIT:-55}); do
  git fetch -q origin ci-log && git show FETCH_HEAD:log.txt | head -1 | grep -q "$(git rev-parse HEAD)" && break; sleep 10
done
git show FETCH_HEAD:log.txt | sed 's#/Users/runner/work/mef-ios/mef-ios/##g' | grep -E "^commit|^result|error:" | sort -u | cut -c1-260 | head -60
