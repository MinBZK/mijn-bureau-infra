#!/usr/bin/env bash

# Unit tests for the Conftest policies in policy/.
#
# Every directory under tests/policy-fixtures/<rule>/ contains a pass.yaml and
# a fail.yaml fixture. The script runs policy/<rule>.rego against both and
# asserts the expected outcome: pass.yaml must produce no deny and no warn,
# fail.yaml must produce at least one deny or warn.
#
# Usage: ./scripts/policy-tests.sh

set -uo pipefail

FIXTURES_DIR="tests/policy-fixtures"
POLICY_DIR="policy"

if ! command -v conftest &> /dev/null; then
  echo "conftest could not be found. Install it from https://www.conftest.dev/install/"
  exit 1
fi

if [ ! -d "$FIXTURES_DIR" ]; then
  echo "Fixture directory $FIXTURES_DIR not found; run this script from the repository root."
  exit 1
fi

failures=0
checked=0

for fixture_dir in "$FIXTURES_DIR"/*/; do
  [ -d "$fixture_dir" ] || continue

  rule=$(basename "$fixture_dir")
  policy_file="$POLICY_DIR/${rule}.rego"

  if [ ! -f "$policy_file" ]; then
    printf "FAILED: %s has fixtures but %s does not exist\n" "$fixture_dir" "$policy_file"
    failures=$((failures + 1))
    continue
  fi

  for fixture in pass fail; do
    fixture_file="${fixture_dir}${fixture}.yaml"

    if [ ! -f "$fixture_file" ]; then
      printf "FAILED: missing fixture %s\n" "$fixture_file"
      failures=$((failures + 1))
      continue
    fi

    checked=$((checked + 1))

    if conftest test "$fixture_file" --policy "$policy_file" --parser yaml --fail-on-warn --quiet > /dev/null 2>&1; then
      actual=pass
    else
      actual=fail
    fi

    if [ "$actual" = "$fixture" ]; then
      printf "PASSED: %s\n" "$fixture_file"
    else
      printf "FAILED: %s (expected %s, got %s)\n" "$fixture_file" "$fixture" "$actual"
      conftest test "$fixture_file" --policy "$policy_file" --parser yaml --fail-on-warn || true
      failures=$((failures + 1))
    fi
  done
done

if [ "$failures" -ne 0 ]; then
  printf "\n%d of %d policy fixture(s) failed\n" "$failures" "$checked"
  exit 1
fi

printf "\nAll %d policy fixtures passed\n" "$checked"
