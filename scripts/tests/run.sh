#!/bin/bash
# run.sh: run every host test (scripts/tests/test-*.sh) and print a summary.
# .github/workflows/tests.yml uses it. A test fails when it exits with an
# error, prints a FAIL line, or skips a part (a missing tool, no docker, a
# fixture that does not build). A skip is a failure, so that a green run means
# that every part ran. The tests need bash, busybox, docker with armv7
# containers, git, jq, openssl, python3 and zstd.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
LOG=$(mktemp); trap 'rm -f "$LOG"' EXIT
TOTAL=0 BAD=0 SUMMARY=
for t in "$HERE"/test-*.sh; do
	name=$(basename "$t")
	TOTAL=$((TOTAL + 1))
	echo "=== $name"
	start=$SECONDS
	"$t" </dev/null 2>&1 | tee "$LOG"
	rc=${PIPESTATUS[0]}
	why=
	[ "$rc" = 0 ] || why="exit $rc"
	grep -qE '^[[:space:]]*FAIL' "$LOG" && why="${why:+$why, }FAIL line"
	grep -viE '^[[:space:]]*(ok|PASS|FAIL|WARN|NOTE):|^::' "$LOG" | grep -qi 'skipped' && why="${why:+$why, }skipped part"
	n=$(grep -cE '^[[:space:]]*(ok|PASS):' "$LOG")
	w=$(grep -cE '^[[:space:]]*WARN:' "$LOG")
	# A warning does not fail the run. On GitHub it shows on the run page.
	[ -z "${GITHUB_ACTIONS:-}" ] || sed -n "s/^[[:space:]]*WARN: /::warning title=$name::/p" "$LOG"
	line="$name: $n ok, $w warnings, $((SECONDS - start))s"
	if [ -n "$why" ]; then
		BAD=$((BAD + 1)); line="FAIL $line ($why)"
		[ -z "${GITHUB_ACTIONS:-}" ] || echo "::error title=$name::$why"
	else
		line="PASS $line"
	fi
	SUMMARY="$SUMMARY$line
"
done
echo "=== summary"
printf '%s' "$SUMMARY"
echo "$TOTAL tests, $BAD failed"
[ "$TOTAL" -gt 0 ] && [ "$BAD" = 0 ]
