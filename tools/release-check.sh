#!/usr/bin/env bash
# Pre-release check: the whole pipeline test suite on this machine, with the local data.
# Usage: tools/release-check.sh
#
# The real-data tests (test_questiedb, test_poi, test_dungeon_quests and others) skip when
# data/raw and data/vendor are absent. Those are not in git, so CI never has them and never runs
# those tests. Run this on a machine with the data before a release: it runs
# `.venv/bin/pytest pipeline/tests -q -rs` (-rs lists the skip reasons) and fails (exit 1) when
# any test fails or is skipped. xfailed, xpassed and deselected tests do not fail it (pytest's
# own exit status decides a strict xpass). It is a local tool, not a CI step: without the data
# it always fails.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PYTEST="$ROOT/.venv/bin/pytest"
if [ ! -x "$PYTEST" ]; then
  echo "error: $PYTEST not found (create the virtualenv first)" >&2
  exit 2
fi

log="$(mktemp)"
trap 'rm -f "$log"' EXIT

set +e
"$PYTEST" pipeline/tests -q -rs 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
set -e

# pytest ends with the summary line, e.g. "719 passed, 10 skipped, 1 xfailed in 9.00s" (some
# versions pad it with "="): counts of passed, failed, skipped, xfailed, xpassed, deselected,
# errors and warnings, then the time.
summary="$(tail -n 1 "$log" | sed -e 's/^=* *//' -e 's/ *=*$//')"
if [ "$status" -ne 0 ]; then
  echo "release check: FAILED (pytest exit $status): $summary" >&2
  exit 1
fi
if ! printf '%s\n' "$summary" | grep -Eq '^[0-9]+ [a-z]+(, [0-9]+ [a-z]+)* in [0-9.]+s'; then
  echo "release check: FAILED, no pytest summary line: $summary" >&2
  exit 1
fi
if printf '%s\n' "$summary" | grep -Eq '(^|, )[0-9]+ skipped(,| in )'; then
  echo "release check: FAILED, tests were skipped (is the local data in data/raw and data/vendor?): $summary" >&2
  exit 1
fi
echo "release check: OK ($summary)"
