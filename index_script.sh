#!/usr/bin/env bash

set -euo pipefail

BASE_DIR="${1:-.}"
OUTPUT_JSON="${2:-lo_runs.json}"

collect_file_stats() {
    local search_dir="$1"
    local pattern="$2"
    local mode="$3"

    if [[ ! -d "$search_dir" ]]; then
        echo '[]'
        return
    fi

    find "$search_dir" -mindepth 1 -maxdepth 1 -type f -name "$pattern" -print |
    LC_ALL=C sort |
    while IFS= read -r file; do
        [[ -n "$file" ]] || continue

        local file_name size_bytes
        file_name="$(basename "$file")"
        size_bytes="$(wc -c < "$file" | tr -d '[:space:]')"

        case "$mode" in
            lines)
                local line_count
                line_count="$(wc -l < "$file" | tr -d '[:space:]')"
                jq -n \
                  --arg file "$file_name" \
                  --argjson size_bytes "$size_bytes" \
                  --argjson line_count "$line_count" \
                  '{file: $file, size_bytes: $size_bytes, line_count: $line_count}'
                ;;
            list_size)
                local list_size
                list_size="$(jq 'length' "$file")"
                jq -n \
                  --arg file "$file_name" \
                  --argjson size_bytes "$size_bytes" \
                  --argjson list_size "$list_size" \
                  '{file: $file, size_bytes: $size_bytes, list_size: $list_size}'
                ;;
            *)
                echo "Unknown mode: $mode" >&2
                exit 1
                ;;
        esac
    done | jq -s '.'
}

parse_run_log() {
    local run_log="$1"

    if [[ ! -f "$run_log" ]]; then
        echo '{"run_start":null,"run_end":null,"tags":{}}'
        return
    fi

    local tmpfile
    tmpfile="$(mktemp)"
    printf '%s\n' '{"run_start":null,"run_end":null,"tags":{}}' > "$tmpfile"

    while IFS= read -r line; do
        [[ -n "$line" ]] || continue

        local ts rest tag

        ts="${line%% *}"
        rest="${line#* }"

        case "$rest" in
            "LO2 Run started")
                jq --argjson ts "$ts" '.run_start = $ts' "$tmpfile" > "${tmpfile}.new"
                mv "${tmpfile}.new" "$tmpfile"
                ;;
            "LO2 Run ended")
                jq --argjson ts "$ts" '.run_end = $ts' "$tmpfile" > "${tmpfile}.new"
                mv "${tmpfile}.new" "$tmpfile"
                ;;
            "Starting locust test for tag '"*"'"*" with duration "*)
                tag="${rest#Starting locust test for tag \'}"
                tag="${tag%%\' with duration *}"
                jq \
                  --arg tag "$tag" \
                  --argjson ts "$ts" \
                  '.tags[$tag].start = $ts' \
                  "$tmpfile" > "${tmpfile}.new"
                mv "${tmpfile}.new" "$tmpfile"
                ;;
            "Finished locust test for tag '"*"'")
                tag="${rest#Finished locust test for tag \'}"
                tag="${tag%\'}"
                jq \
                  --arg tag "$tag" \
                  --argjson ts "$ts" \
                  '.tags[$tag].end = $ts' \
                  "$tmpfile" > "${tmpfile}.new"
                mv "${tmpfile}.new" "$tmpfile"
                ;;
        esac
    done < "$run_log"

    cat "$tmpfile"
    rm -f "$tmpfile"
}

find "$BASE_DIR" -mindepth 1 -maxdepth 1 -type d -name 'LO2_run_*' -print |
LC_ALL=C sort |
while IFS= read -r run_dir; do
    [[ -n "$run_dir" ]] || continue

    run_name="$(basename "$run_dir")"
    run_meta="$(parse_run_log "$run_dir/run_log.log")"

    run_start="$(printf '%s\n' "$run_meta" | jq '.run_start')"
    run_end="$(printf '%s\n' "$run_meta" | jq '.run_end')"

    subdirs_json="$(
        find "$run_dir" -mindepth 1 -maxdepth 1 -type d -print |
        LC_ALL=C sort |
        while IFS= read -r subdir; do
            [[ -n "$subdir" ]] || continue

            sub_name="$(basename "$subdir")"
            sub_start="$(printf '%s\n' "$run_meta" | jq --arg tag "$sub_name" '.tags[$tag].start // null')"
            sub_end="$(printf '%s\n' "$run_meta" | jq --arg tag "$sub_name" '.tags[$tag].end // null')"

            logs_json="$(collect_file_stats "$subdir" '*.log' lines)"
            traces_json="$(collect_file_stats "$subdir/metrics" 'traces*.csv' lines)"
            metrics_json="$(collect_file_stats "$subdir/metrics" 'metric*.json' list_size)"

            jq -n \
              --arg name "$sub_name" \
              --argjson start "$sub_start" \
              --argjson end "$sub_end" \
              --argjson logs "$logs_json" \
              --argjson traces "$traces_json" \
              --argjson metrics "$metrics_json" \
              '{
                  name: $name,
                  start: $start,
                  end: $end,
                  logs: $logs,
                  traces: $traces,
                  metrics: $metrics
              }'
        done |
        jq -s '.'
    )"

    jq -n \
      --arg run "$run_name" \
      --argjson start "$run_start" \
      --argjson end "$run_end" \
      --argjson subdirectories "$subdirs_json" \
      '{
          ($run): {
              start: $start,
              end: $end,
              subdirectories: $subdirectories
          }
      }'
done |
jq -s 'add // {}' > "$OUTPUT_JSON"

echo "Wrote $OUTPUT_JSON"