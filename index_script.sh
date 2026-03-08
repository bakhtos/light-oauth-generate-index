#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="${1:-.}"
OUTPUT_JSON="${2:-lo_runs.json}"

collect_line_stats() {
    local search_dir="$1"
    local pattern="$2"

    if [[ ! -d "$search_dir" ]]; then
        printf '[]\n'
        return
    fi

    find "$search_dir" -mindepth 1 -maxdepth 1 -type f -name "$pattern" -print 2>/dev/null |
    LC_ALL=C sort |
    while IFS= read -r file; do
        [[ -n "$file" ]] || continue

        local file_name size_bytes line_count
        file_name="$(basename "$file")"
        size_bytes="$(wc -c < "$file" | tr -d '[:space:]')"
        line_count="$(wc -l < "$file" | tr -d '[:space:]')"

        jq -n \
            --arg file "$file_name" \
            --argjson size_bytes "$size_bytes" \
            --argjson line_count "$line_count" \
            '{file: $file, size_bytes: $size_bytes, line_count: $line_count}'
    done | jq -s '.'
}

collect_metrics_summary() {
    local search_dir="$1"
    local file_count=0
    local total_size_bytes=0

    if [[ ! -d "$search_dir" ]]; then
        printf '%s\n' '{"file_count":0,"total_size_bytes":0}'
        return
    fi

    while IFS= read -r file; do
        [[ -n "$file" ]] || continue

        local size_bytes
        size_bytes="$(wc -c < "$file" | tr -d '[:space:]')"

        file_count=$((file_count + 1))
        total_size_bytes=$((total_size_bytes + size_bytes))
    done < <(
        find "$search_dir" -mindepth 1 -maxdepth 1 -type f -name 'metric*.json' -print 2>/dev/null |
        LC_ALL=C sort
    )

    printf '{"file_count":%d,"total_size_bytes":%d}\n' "$file_count" "$total_size_bytes"
}

parse_run_log() {
    local run_log="$1"

    if [[ ! -f "$run_log" ]]; then
        printf '%s\n' '{"run_start":null,"run_end":null,"subdirs":[]}'
        return
    fi

    jq -Rn '
        def start_capture:
            capture("^(?<ts>[0-9]+) Starting locust test for tag '\''(?<tag>[^'\'']+)'\'' with duration ");
        def end_capture:
            capture("^(?<ts>[0-9]+) Finished locust test for tag '\''(?<tag>[^'\'']+)'\''$");
        def run_start_capture:
            capture("^(?<ts>[0-9]+) LO2 Run started$");
        def run_end_capture:
            capture("^(?<ts>[0-9]+) LO2 Run ended$");

        reduce inputs as $line (
            {run_start:null, run_end:null, subdirs:[], seen:{}};

            if ($line | test("^[0-9]+ LO2 Run started$")) then
                .run_start = (($line | run_start_capture).ts | tonumber)

            elif ($line | test("^[0-9]+ LO2 Run ended$")) then
                .run_end = (($line | run_end_capture).ts | tonumber)

            elif ($line | test("^[0-9]+ Starting locust test for tag '\''")) then
                ($line | start_capture) as $m
                | if .seen[$m.tag] then
                    .
                  else
                    .seen[$m.tag] = true
                    | .subdirs += [{
                        name: $m.tag,
                        start: ($m.ts | tonumber),
                        end: null
                    }]
                  end

            elif ($line | test("^[0-9]+ Finished locust test for tag '\''")) then
                ($line | end_capture) as $m
                | .subdirs |= map(
                    if .name == $m.tag then
                        .end = ($m.ts | tonumber)
                    else
                        .
                    end
                  )

            else
                .
            end
        )
        | del(.seen)
    ' < "$run_log"
}

base_name="$(basename "$BASE_DIR")"

runs_json="$(
    find "$BASE_DIR" -mindepth 1 -maxdepth 1 -type d -name 'LO2_run_*' -print |
    LC_ALL=C sort |
    while IFS= read -r run_dir; do
        [[ -n "$run_dir" ]] || continue

        run_name="$(basename "$run_dir")"
        run_meta="$(parse_run_log "$run_dir/run_log.log")"

        subdirs_json="$(
            jq -c '.subdirs[]' <<< "$run_meta" |
            while IFS= read -r sub_meta; do
                name="$(jq -r '.name' <<< "$sub_meta")"
                start="$(jq '.start' <<< "$sub_meta")"
                end="$(jq '.end' <<< "$sub_meta")"

                subdir="$run_dir/$name"

                logs_json="$(collect_line_stats "$subdir" '*.log')"
                traces_json="$(collect_line_stats "$subdir/metrics" 'traces*.csv')"
                metrics_json="$(collect_metrics_summary "$subdir/metrics")"

                jq -n \
                    --arg name "$name" \
                    --argjson start "$start" \
                    --argjson end "$end" \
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
            done | jq -s '.'
        )"

        jq -n \
            --arg name "$run_name" \
            --argjson start "$(jq '.run_start' <<< "$run_meta")" \
            --argjson end "$(jq '.run_end' <<< "$run_meta")" \
            --argjson subdirectories "$subdirs_json" \
            '{
                name: $name,
                start: $start,
                end: $end,
                subdirectories: $subdirectories
            }'
    done | jq -s '.'
)"

jq -n \
    --arg base "$base_name" \
    --argjson runs "$runs_json" \
    '{($base): $runs}' > "$OUTPUT_JSON"

echo "Wrote $OUTPUT_JSON"