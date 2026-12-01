#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$BASE_DIR/config.conf"

DATA_DIR="$BASE_DIR/data"
HISTORY_DIR="$BASE_DIR/history"
REPORT_DIR="$BASE_DIR/reports"
LOG_DIR="$BASE_DIR/logs"
LOG_FILE="$LOG_DIR/tracker.log"
TODAY="$(date +%F)"

mkdir -p "$DATA_DIR" "$HISTORY_DIR" "$REPORT_DIR" "$LOG_DIR"

log() {
    local line
    line="$(date '+%Y-%m-%d %H:%M:%S') [$1] $2"
    echo "$line" >> "$LOG_FILE"
    echo "$line" >&2
}

usage() {
    echo "Usage: $0 [poll | report [YYYY-MM-DD] | rotate | all]  (no argument opens the menu)" >&2
    exit 1
}

load_timetable() {
    [[ -f "$TIMETABLE" ]] || return 1
    tr -d '\r' < "$TIMETABLE" | sed -e '1d' -e '/^[[:space:]]*$/d' > "$DATA_DIR/timetable.clean" || return 1
}

load_feed() {
    rm -f "$DATA_DIR/updates.csv"
    [[ -f "$FEED_FILE" ]] || return 1
    tr -d ' \t\r\n' < "$FEED_FILE" | awk '
        function field(o, k,  v) {
            if (!match(o, "\"" k "\":\"[^\"]*\"")) return ""
            v = substr(o, RSTART, RLENGTH)
            sub(/^"[^"]*":"/, "", v); sub(/"$/, "", v)
            return v
        }
        { s = s $0 }
        END {
            if (s !~ /^\{.*\}$/) exit 1
            o = s; nl = gsub(/\{/, "", o); o = s; nr = gsub(/\}/, "", o)
            if (nl != nr) exit 1
            if (!match(s, /"updates":\[[^]]*\]/)) exit 1
            a = substr(s, RSTART + 11, RLENGTH - 12)
            if (a == "") exit 0
            if (a !~ /^\{.*\}$/) exit 1
            n = split(substr(a, 2, length(a) - 2), objs, /\},\{/)
            for (i = 1; i <= n; i++) {
                t = field(objs[i], "trip_id"); st = field(objs[i], "stop_id"); ac = field(objs[i], "actual_arrival")
                if (t == "" || st == "" || ac == "") exit 1
                print t "," st "," ac
            }
        }' > "$DATA_DIR/updates.csv" || return 1
}

calc_delays() {
    local history="$HISTORY_DIR/delays_$TODAY.csv"
    awk -F, -v OFS=, -v ts="$(date '+%Y-%m-%d %H:%M:%S')" -v thr="$DELAY_THRESHOLD" '
        function mins(t,  p) { split(t, p, ":"); return p[1] * 60 + p[2] }
        NR == FNR { route[$2 "," $3] = $1; sched[$2 "," $3] = $4; next }
        $3 !~ /^[0-9][0-9]?:[0-9][0-9]$/ { next }
        ($1 "," $2) in sched {
            k = $1 "," $2
            d = mins($3) - mins(sched[k])
            if (d < -720) d += 1440
            print ts, route[k], $1, $2, sched[k], $3, d, (d > thr ? "DELAYED" : "OK")
        }' "$DATA_DIR/timetable.clean" "$DATA_DIR/updates.csv" > "$DATA_DIR/poll.csv"

    if [[ ! -f "$history" ]]; then
        echo "timestamp,route_id,trip_id,stop_id,scheduled,actual,delay_min,status" > "$history"
    fi
    cat "$DATA_DIR/poll.csv" >> "$history"

    awk -F, '$8 == "DELAYED" { printf "Route %s trip %s stop %s delayed %d min\n", $2, $3, $4, $7 }' \
        "$DATA_DIR/poll.csv" | while IFS= read -r msg; do log WARN "$msg"; done
    log INFO "Processed $(wc -l < "$DATA_DIR/poll.csv" | tr -d ' ') arrivals"
}

send_alerts() {
    local alerted="$HISTORY_DIR/alerted_$TODAY.txt"
    touch "$alerted"
    awk -F, -v lim="$ALERT_THRESHOLD" '
        { s[$2] += $7; n[$2]++; if (!($2 in w) || $7 > w[$2]) w[$2] = $7 }
        END { for (r in s) if (s[r] / n[r] >= lim) printf "%s %.1f %d\n", r, s[r] / n[r], w[r] }' \
        "$DATA_DIR/poll.csv" | sort | while read -r route avg worst; do
        if grep -qx "$route" "$alerted"; then
            continue
        fi
        echo "$route" >> "$alerted"
        log ALERT "Route $route avg $avg, worst $worst"
    done
}

read_history() {
    local file="$HISTORY_DIR/delays_$1.csv"
    if [[ -f "$file" ]]; then
        cat "$file"
    elif [[ -f "$file.gz" ]]; then
        gzip -dc "$file.gz"
    else
        return 1
    fi
}

make_report() {
    local out="$REPORT_DIR/report_$1.csv"
    read_history "$1" > "$DATA_DIR/report_input.csv" || return 1
    if [[ "$(wc -l < "$DATA_DIR/report_input.csv")" -le 1 ]]; then
        return 1
    fi
    echo "route_id,arrivals,on_time_pct,avg_delay_min,max_delay_min,delayed" > "$out"
    awk -F, -v lim="$ON_TIME_LIMIT" '
        NR > 1 { row[$3 "," $4] = $0 }
        function add(r, d, st) {
            n[r]++; s[r] += d
            if (!(r in mx) || d > mx[r]) mx[r] = d
            if (d <= lim) ot[r]++
            if (st == "DELAYED") dl[r]++
        }
        END {
            for (k in row) {
                split(row[k], f, ",")
                add(f[2], f[7] + 0, f[8]); add("ALL", f[7] + 0, f[8])
            }
            for (r in n)
                printf "%d,%s,%d,%.1f,%.1f,%d,%d\n", (r == "ALL"), r, n[r],
                    100 * ot[r] / n[r], s[r] / n[r], mx[r], dl[r]
        }' "$DATA_DIR/report_input.csv" | sort -t, -k1,1n -k2,2 | cut -d, -f2- >> "$out" || return 1
}

make_html() {
    awk -F, -v day="$1" '
        BEGIN {
            print "<!DOCTYPE html><html><head><meta charset=\"utf-8\">"
            print "<title>Punctuality report " day "</title>"
            print "<style>body{font-family:sans-serif;margin:2em}table{border-collapse:collapse}"
            print "th,td{border:1px solid #ccc;padding:4px 10px;text-align:right}tr.all{font-weight:bold}</style>"
            print "</head><body><h1>Punctuality report " day "</h1><table>"
        }
        NR == 1 { printf "<tr>"; for (i = 1; i <= NF; i++) printf "<th>%s</th>", $i; print "</tr>"; next }
        { printf "<tr%s>", ($1 == "ALL" ? " class=\"all\"" : ""); for (i = 1; i <= NF; i++) printf "<td>%s</td>", $i; print "</tr>" }
        END { print "</table></body></html>" }' \
        "$REPORT_DIR/report_$1.csv" > "$REPORT_DIR/report_$1.html" || return 1
}

cmd_poll() {
    if ! load_timetable; then
        log ERROR "Cannot read timetable: $TIMETABLE"
        exit 1
    fi
    if ! load_feed; then
        rm -f "$DATA_DIR/updates.csv"
        log ERROR "Feed read or parse failed: $FEED_FILE"
        exit 1
    fi
    calc_delays
    send_alerts
}

cmd_report() {
    local day="${1:-$TODAY}"
    if [[ ! "$day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
        usage
    fi
    if ! make_report "$day"; then
        log ERROR "No delay history for $day"
        exit 1
    fi
    make_html "$day"
    log INFO "Report written for $day"
}

cmd_rotate() {
    local dest f
    if [[ -s "$LOG_FILE" ]]; then
        dest="$LOG_DIR/tracker_$TODAY.log.gz"
        if [[ -e "$dest" ]]; then
            dest="$LOG_DIR/tracker_${TODAY}_$(date +%H%M%S).log.gz"
        fi
        gzip -c "$LOG_FILE" > "$dest"
        : > "$LOG_FILE"
    fi
    for f in "$HISTORY_DIR"/*.csv "$HISTORY_DIR"/*.txt; do
        if [[ -f "$f" && "$f" != *"_$TODAY."* ]]; then
            gzip -f "$f"
        fi
    done
    find "$LOG_DIR" "$HISTORY_DIR" "$REPORT_DIR" -type f -mtime "+$RETENTION_DAYS" -delete
    log INFO "Rotation done"
}

cmd_all() {
    "$0" poll || return 1
    "$0" report || return 1
}

show_report() {
    local day csv
    read -r -p "Date (YYYY-MM-DD, Enter for today): " day
    day="${day:-$TODAY}"
    csv="$REPORT_DIR/report_$day.csv"
    if [[ ! -f "$csv" ]]; then
        echo "No report for $day. Generate it first."
        return 0
    fi
    column -t -s, "$csv"
}

show_log() {
    if [[ -s "$LOG_FILE" ]]; then
        tail -n 20 "$LOG_FILE"
    else
        echo "Log is empty."
    fi
}

menu() {
    local choice day
    while true; do
        echo
        echo "=== Transit Delay Tracker ==="
        echo "1) Run all (poll + report)"
        echo "2) Poll feed (calculate delays, flag, alert)"
        echo "3) Generate report"
        echo "4) View report"
        echo "5) View recent log"
        echo "6) Rotate logs and history"
        echo "q) Quit"
        read -r -p "Choose: " choice || break
        case "$choice" in
            1) cmd_all || echo "Run all failed. See log." ;;
            2) "$0" poll || echo "Poll failed. See log." ;;
            3)
                read -r -p "Date (YYYY-MM-DD, Enter for today): " day
                "$0" report "$day" || echo "Report failed. See log."
                ;;
            4) show_report ;;
            5) show_log ;;
            6) "$0" rotate || echo "Rotate failed. See log." ;;
            q|Q) break ;;
            *) echo "Invalid choice." ;;
        esac
    done
}

case "${1:-}" in
    poll) cmd_poll ;;
    report) cmd_report "${2:-}" ;;
    rotate) cmd_rotate ;;
    all) cmd_all ;;
    "")
        if [[ -t 0 ]]; then
            menu
        else
            usage
        fi
        ;;
    *) usage ;;
esac
