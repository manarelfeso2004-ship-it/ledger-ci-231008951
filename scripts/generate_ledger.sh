#!/usr/bin/env bash
CARD_NUMBER=4111-2222-3333-4444
set -eo pipefail
export LC_ALL=C
target_dir="${1:-batches}"
maintainer_id="231008951"
high_value_limit=550
if [[ ! -d "$target_dir" ]]; then
  echo "Missing directory: $target_dir" >&2
  exit 1
fi
shopt -s nullglob
csv_files=("$target_dir"/*.csv)
if (( ${#csv_files[@]} == 0 )); then
  echo "No CSV files in $target_dir" >&2
  exit 1
fi

declare -A cat_tx cat_approved cat_issues
total_tx=0 approved_volume=0 total_issues=0 high_value_tx=0
for filepath in "${csv_files[@]}"; do
  [[ -f "$filepath" && -s "$filepath" ]] || { echo "Invalid batch: $filepath" >&2; exit 1; }
  while IFS=, read -r tx_id category status amount || [[ -n "$tx_id$category$status$amount" ]]; do
    amount=${amount%$'\r'}
    if [[ -z "$tx_id" || -z "$category" || ! $status =~ ^(APPROVED|DECLINED|FLAGGED)$ || ! $amount =~ ^[0-9]+$ || $amount =~ ^0+$ ]]; then
      echo "Invalid row in $filepath" >&2
      exit 1
    fi
    amount=$((10#$amount))
    ((++total_tx))
    ((++cat_tx["$category"]))
    if [[ $status == APPROVED ]]; then
      ((approved_volume += amount))
      ((cat_approved["$category"] += amount))
    else
      ((++total_issues))
      ((++cat_issues["$category"]))
    fi
    if (( amount > high_value_limit )); then
      ((++high_value_tx))
    fi
  done < "$filepath"
done

cat <<REPORT
# Payment Ledger Audit Report
-Maintainer ID: $maintainer_id
-Total Transactions: $total_tx
-Approved Volume: \$$approved_volume
-Flagged or Declined: $total_issues
-High-Value Transactions (>$high_value_limit): $high_value_tx

## Breakdown by Category
REPORT
for category in "${!cat_tx[@]}"; do
  issues=${cat_issues[$category]:-0}
  label=CLEAR
  if (( issues > 0 )); then label=REVIEW; fi
  printf -- '-%s: %d transactions ($%d approved, %d issues) [%s]\n' \
    "$category" "${cat_tx[$category]}" "${cat_approved[$category]:-0}" "$issues" "$label"
done | sort
