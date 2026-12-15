#!/usr/bin/env bash
shopt -s nullglob
failures=0
fail() {
  echo "[FAIL] $*" >&2
  ((failures+=1))
}

check_structure() {
  local dir
  for dir in batches scripts tests/sample_batches; do
    [[ -d $dir ]] || fail "Missing directory: $dir"
  done
  [[ -f tests/expected_output.txt ]] || fail 'Missing expected output'
}

check_scripts() {
  local script first
  for script in scripts/*.sh; do
    IFS= read -r first < "$script"
    [[ $first == '#!/usr/bin/env bash' || $first == '#!/bin/bash' ]] || fail "Bad shebang: $script"
    [[ -x $script ]] || fail "Not executable: $script"
    bash -n "$script" || fail "Syntax error: $script"
  done
}

check_secrets() {
  local rc
  grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/ >/dev/null
  rc=$?
  if (( rc == 0 )); then fail 'Credential marker found in batches or scripts'; fi
  if (( rc > 1 )); then fail 'Secret scan could not finish'; fi
}

check_batches() {
  local file tx_id category status amount extra n
  local files=(batches/*.csv)
  (( ${#files[@]} )) || fail 'No CSV batches'
  for file in "${files[@]}"; do
    [[ -f $file && -s $file ]] || { fail "Empty batch: $file"; continue; }
    n=0
    # read discards a final empty field, so count separators independently.
    awk -F, 'NF != 4 {exit 1}' "$file" || fail "Expected four columns in $file"
    while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id$category$status$amount$extra" ]]; do
      ((++n))
      amount=${amount%$'\r'}
      [[ -n $tx_id && -n $category && -z $extra ]] || fail "$file:$n invalid columns"
      [[ $status =~ ^(APPROVED|DECLINED|FLAGGED)$ ]] || fail "$file:$n invalid status"
      [[ $amount =~ ^[0-9]+$ && ! $amount =~ ^0+$ ]] || fail "$file:$n invalid amount"
    done < "$file"
  done
}

check_functional_test() {
  local rc
  diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt
  rc=$?
  ./scripts/generate_ledger.sh tests/sample_batches >/dev/null || fail 'Report generator failed'
  (( rc == 0 )) || fail 'Sample report differs from expected output'
}

for phase in check_structure check_scripts check_secrets check_batches check_functional_test; do
  echo "Running $phase"
  "$phase"
done
if (( failures == 0 )); then
  echo 'RESULT: ALL CHECKS PASSED!'
  exit 0
fi
echo "RESULT: $failures CHECK(S) FAILED!" >&2
exit 1
