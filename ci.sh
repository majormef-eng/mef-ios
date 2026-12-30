#!/usr/bin/env bash
# sends the code and waits for the cloud build's report: bash ci.sh "what changed"
# with [look] in the text it also waits for the pictures from the simulator and puts them in build/look-<commit>,
# with [move] for a film of how the pages move, with [all] for both
cd "$(dirname "$0")"
# the dictionaries are one for all three apps: here they only travel along
mkdir -p Resources/lang; cp ../shared/mef/lang/??.json Resources/lang/ 2>/dev/null || echo "{}" > Resources/lang/en.json
if [ -n "$1" ]; then git add -A; git commit -q -m "$1

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"; git push -q; fi
head=$(git rev-parse HEAD); said=$(git log -1 --format=%B)
wait_for() {
  for i in $(seq 1 110); do
    git fetch -q origin "+$1:refs/remotes/origin/$1" 2>/dev/null && git show "origin/$1:log.txt" 2>/dev/null | head -1 | grep -q "$head" && break; sleep 10
  done
  echo "== $1"; git show "origin/$1:log.txt" | sed 's#/Users/runner/work/mef-ios/mef-ios/##g' | grep -E "^commit|^result|error:" | sort -u | cut -c1-260 | head -60
}
wait_for ci-log
if git show origin/ci-log:log.txt | grep -q "^result success"; then
  git fetch -q origin +ipa:refs/remotes/origin/ipa
  [ "$(git show origin/ipa:commit.txt)" = "$head" ] && git show origin/ipa:MEF.ipa > MEF.ipa && ls -la MEF.ipa
fi
fetch() {
  wait_for "$1"; out="build/look-${head:0:7}"; mkdir -p "$out/$2"; git archive "origin/$1" | tar -x -C "$out/$2"; echo "$out/$2"
}
if echo "$said" | grep -qE '\[(look|new|stream|note|site|all)\]'; then fetch ci-look; fi
# the film lies in a folder of its own
if echo "$said" | grep -qE '\[(move|all)\]'; then fetch ci-move move; fetch ci-trace trace; fi
