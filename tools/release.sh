#!/bin/bash
# Build and publish a Dreadsteeders release. Every step is gated on its own exit code.
#   tools/release.sh 0.1.0 "release notes"
# Refuses to publish unless: TOC version matches, the tree is clean, tests pass,
# and the extracted zip holds a non-empty TOC plus every file it lists.
set -u
V="${1:?usage: tools/release.sh X.Y.Z \"notes\"}"
NOTES="${2:-}"
cd "$(dirname "$0")/.." || exit 1
TOC=Dreadsteeders/Dreadsteeders.toc

grep -q "^## Version: $V$" "$TOC" || { echo "STOP: $TOC does not say Version: $V"; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "STOP: uncommitted changes"; exit 1; }
git rev-parse "v$V" >/dev/null 2>&1 && { echo "STOP: tag v$V already exists"; exit 1; }

LOG=/tmp/dreadsteeders-tests.log
python3 -m unittest discover tests > "$LOG" 2>&1
rc=$?
[ "$rc" -eq 0 ] || { echo "STOP: tests failed (rc=$rc), see $LOG"; tail -20 "$LOG"; exit 1; }
grep -q "^OK" "$LOG" || { echo "STOP: no OK line in $LOG"; exit 1; }

mkdir -p dist
ZIP="dist/Dreadsteeders-v$V.zip"
rm -f "$ZIP"
git archive --format=zip --prefix=Dreadsteeders/ -o "$ZIP" HEAD:Dreadsteeders || { echo "STOP: git archive failed"; exit 1; }

# Check the artifact itself, not the pipeline that made it.
CHECK=$(mktemp -d)
unzip -q "$ZIP" -d "$CHECK" || { echo "STOP: zip does not extract"; exit 1; }
[ "$(ls "$CHECK")" = "Dreadsteeders" ] || { echo "STOP: zip top level is not just Dreadsteeders/"; exit 1; }
[ -s "$CHECK/Dreadsteeders/Dreadsteeders.toc" ] || { echo "STOP: TOC missing or empty in the zip"; exit 1; }
grep -q "^## Version: $V$" "$CHECK/Dreadsteeders/Dreadsteeders.toc" || { echo "STOP: zipped TOC has the wrong version"; exit 1; }
for f in $(grep -E '^[A-Za-z_]+\.lua' "$CHECK/Dreadsteeders/Dreadsteeders.toc"); do
  [ -s "$CHECK/Dreadsteeders/$f" ] || { echo "STOP: $f listed in the TOC but missing or empty in the zip"; exit 1; }
done
[ -s "$CHECK/Dreadsteeders/Bindings.xml" ] || { echo "STOP: Bindings.xml missing from the zip"; exit 1; }
for f in media/Geist-Regular.ttf media/Geist-SemiBold.ttf media/GeistMono-Regular.ttf media/OFL.txt; do
  [ -s "$CHECK/Dreadsteeders/$f" ] || { echo "STOP: $f missing from the zip"; exit 1; }
done
echo "zip OK: $(unzip -l "$ZIP" | tail -1)"
rm -rf "$CHECK"

git tag -a "v$V" -m "Dreadsteeders v$V" || { echo "STOP: tag failed"; exit 1; }
git push origin main "v$V" || { echo "STOP: push failed"; exit 1; }
gh release create "v$V" "$ZIP" --title "Dreadsteeders v$V" --notes "$NOTES" --latest || { echo "STOP: gh release failed"; exit 1; }
echo "published v$V"
