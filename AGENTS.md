AGENTS.md: Public Transport Timetable & Delay Tracker
Project

A shell script that processes bus/train timetable data along with real-time delay updates to generate punctuality reports and alerts.

Scope (strict)

Build only these features. Do not add anything else: no extra flags, formats, dashboards, databases, retries or "nice to haves".

Ingest timetable data (CSV) and live delay feeds (local JSON file, parsed with tr + awk; no curl or jq)
Compare scheduled vs actual arrival times → calculate delay minutes
Flag vehicles delayed beyond a threshold (e.g. >15 minutes)
Generate a daily summary report (on-time %, average delay) in CSV + HTML (table only, no charts of any kind)
Alerts for heavily delayed routes, shown in the terminal and logged as ALERT (no email)
Maintain logs and rotate them for historical analysis
One main file: every feature is reachable from tracker.sh through an interactive menu
Tech (only these)

bash, awk, sed, cron. Plus standard coreutils (date, find, gzip, grep, sort, wc, tail, column, tr). Do not use jq or curl. No Python, Node, Perl or extra packages.

Layout (project root is the repo root)
├── tracker.sh          # main script: menu (no args) | poll | report [YYYY-MM-DD] | rotate | all
├── config.conf         # paths and thresholds (sourced by tracker.sh)
├── tracker.cron        # cron schedule
├── timetable.csv       # scheduled arrivals
├── sample_feed.json    # sample live feed for testing
├── data/               # working files (auto-created)
├── history/            # delays_YYYY-MM-DD.csv, alerted_YYYY-MM-DD.txt (auto-created)
├── reports/            # report_DATE.csv, report_DATE.html (auto-created)
└── logs/               # tracker.log, tracker_DATE.log.gz (auto-created)
Commands
./tracker.sh: interactive menu (only when run in a terminal): 1 run all, 2 poll, 3 generate report, 4 view report, 5 view recent log, 6 rotate, q quit
./tracker.sh all: poll then report (same as menu option 1; rotate is not included)
./tracker.sh poll: load timetable → read feed file → calc delays → flag → alert (cron, every 5 min)
./tracker.sh report [YYYY-MM-DD]: daily CSV + HTML table (cron, 23:55)
./tracker.sh rotate: gzip today's log and older history, delete files past RETENTION_DAYS (cron, 23:59)
Data formats
timetable.csv: route_id,trip_id,stop_id,scheduled_arrival (HH:MM, header row)
Feed JSON: {"updates":[{"trip_id","stop_id","actual_arrival"}]} (HH:MM)
history/delays_DATE.csv: timestamp,route_id,trip_id,stop_id,scheduled,actual,delay_min,status (status = DELAYED | OK)
reports/report_DATE.csv: route_id,arrivals,on_time_pct,avg_delay_min,max_delay_min,delayed, routes sorted, last row ALL
Config (config.conf)

TIMETABLE, FEED_FILE, ON_TIME_LIMIT (5), DELAY_THRESHOLD (15), ALERT_THRESHOLD (20), RETENTION_DAYS (30). config.conf is sourced after BASE_DIR is set, so it may use $BASE_DIR. FEED_FILE is a local path to the feed JSON; something outside the tracker must keep it up to date.

Behaviour rules
On time = delay ≤ ON_TIME_LIMIT. Flagged = delay > DELAY_THRESHOLD.
Heavily delayed route = route's average delay in the current poll ≥ ALERT_THRESHOLD.
Alert each route at most once per day (tracked in history/alerted_DATE.txt).
The report keeps only the latest reading per trip+stop, because polls repeat updates.
A delay below -720 min means the arrival crossed midnight: add 1440.
Feed read or parse failure (missing file, unbalanced braces, no "updates" array, object missing a field): log ERROR and exit 1. Delete data/updates.csv first so stale data is never processed. Feed values must not contain spaces (whitespace is stripped before parsing).
Log line format: YYYY-MM-DD HH:MM:SS [LEVEL] message. Levels: INFO, WARN, ALERT, ERROR.
Viewing a report shows it in the terminal only (column -t). The HTML file is still written to reports/, but never open it in a browser (no `open` or similar).
Menu options run the subcommands as child processes ("$0" poll etc.), so an exit 1 inside them does not close the menu.
Code style
#!/usr/bin/env bash with set -euo pipefail.
No comments in any project file (tracker.sh, config.conf, tracker.cron). The shebang is the only # line.
One small function per feature step. Quote all variables. Use [[ ]] for tests.
Use awk for calculations and joins, sed for cleaning and text edits, tr + awk for JSON.
Gotchas
Functions called as if ! func run with set -e disabled. Add || return 1 to the steps that can fail inside them.
Don't end a function with a bare [[ ... ]] && cmd. It returns 1 under set -e when the test is false. Use if.
Testing

Run from the project folder with the sample data:

bash
bash -n tracker.sh
./tracker.sh poll     # expect one ALERT line: Route R2 avg 22.5, worst 27
./tracker.sh poll     # expect no second ALERT
./tracker.sh report && cat reports/report_*.csv
./tracker.sh rotate && ls logs history

Expected report on the sample data:

route_id,arrivals,on_time_pct,avg_delay_min,max_delay_min,delayed
R1,4,75.0,6.2,18,1
R2,4,0.0,22.5,27,4
R3,2,100.0,1.5,3,0
ALL,10,50.0,11.8,27,5

Also test failure paths: point FEED_FILE at a missing file and at invalid JSON. Both must log ERROR and exit 1. Remove data/ history/ reports/ logs/ after testing.