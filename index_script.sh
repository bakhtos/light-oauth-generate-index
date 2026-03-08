#!/usr/bin/env bash

set -euo pipefail

BASE_DIR="${1:-.}"
OUTPUT_JSON="${2:-lo_runs.json}"

find "$BASE_DIR" -mindepth 1 -maxdepth 1 -type d -name 'LO2_run_*' -print0 |
while IFS= read -r -d '' run_dir; do
    run_name="$(basename "$run_dir")"

    find "$run_dir" -mindepth 1 -maxdepth 1 -type d -print |
    while IFS= read -r subdir; do
        sub_name="$(basename "$subdir")"

        logs_json="$(
            find "$subdir" -mindepth 1 -maxdepth 1 -type f -name '*.log' -print |
            while IFS= read -r file; do
                file_name="$(basename "$file")"
                size_bytes="$(wc -c < "$file" | tr -d ' ')"
                line_count="$(wc -l < "$file" | tr -d ' ')"

                jq -n \
                  --arg file "$file_name" \
                  --argjson size_bytes "$size_bytes" \
                  --argjson line_count "$line_count" \
                  '{file: $file, size_bytes: $size_bytes, line_count: $line_count}'
            done |
            jq -s '.'
        )"

        traces_json="$(
            find "$subdir/metrics" -mindepth 1 -maxdepth 1 -type f -name 'traces*.csv' -print 2>/dev/null |
            while IFS= read -r file; do
                file_name="$(basename "$file")"
                size_bytes="$(wc -c < "$file" | tr -d ' ')"
                line_count="$(wc -l < "$file" | tr -d ' ')"

                jq -n \
                  --arg file "$file_name" \
                  --argjson size_bytes "$size_bytes" \
                  --argjson line_count "$line_count" \
                  '{file: $file, size_bytes: $size_bytes, line_count: $line_count}'
            done |
            jq -s '.'
        )"

        metrics_json="$(
            find "$subdir/metrics" -mindepth 1 -maxdepth 1 -type f -name 'metric*.json' -print 2>/dev/null |
            while IFS= read -r file; do
                file_name="$(basename "$file")"
                size_bytes="$(wc -c < "$file" | tr -d ' ')"
                list_size="$(jq 'length' "$file")"

                jq -n \
                  --arg file "$file_name" \
                  --argjson size_bytes "$size_bytes" \
                  --argjson list_size "$list_size" \
                  '{file: $file, size_bytes: $size_bytes, list_size: $list_size}'
            done |
            jq -s '.'
        )"

        jq -n \
          --arg name "$sub_name" \
          --argjson logs "$logs_json" \
          --argjson traces "$traces_json" \
          --argjson metrics "$metrics_json" \
            '{name: $name, logs: $logs, traces: $traces, metrics: $metrics}'
    done |
    jq -s --arg run "$run_name" '{($run): .}'
done |
jq -s 'add // {}' > "$OUTPUT_JSON"

echo "Wrote $OUTPUT_JSON"
