# Setup: Transit Delay Tracker

Tracks bus and train delays from a timetable and a live feed. It shows alerts for badly delayed routes and builds a daily punctuality report.

## 1. Requirements

Nothing to install. It uses only `bash`, `awk`, `sed` and standard commands (`tr`, `gzip`, `find`, ...), which macOS and Linux already have.

## 2. Get started

```bash
cd /path/to/public_transport_tracker_delay
chmod +x tracker.sh
./tracker.sh
```

The menu opens:

```
=== Transit Delay Tracker ===
1) Run all (poll + report)
2) Poll feed (calculate delays, flag, alert)
3) Generate report
4) View report
5) View recent log
6) Rotate logs and history
q) Quit
```

**First run:** choose **1**, then choose **4** and press Enter. With the sample data you should see:

```
[ALERT] Route R2 avg 22.5, worst 27

route_id  arrivals  on_time_pct  avg_delay_min  max_delay_min  delayed
R1        4         75.0         6.2            18             1
R2        4         0.0          22.5           27             4
R3        2         100.0        1.5            3              0
ALL       10        50.0         11.8           27             5
```

If you see this, everything works.

## 3. What each option does

| Option | What it does |
|---|---|
| 1 Run all | Poll the feed, then build today's report |
| 2 Poll | Read the timetable and feed, calculate delays, flag vehicles more than 15 min late, alert routes averaging 20+ min |
| 3 Generate report | Build `reports/report_DATE.csv` and `.html` for today or a date you type |
| 4 View report | Print a report's table in the terminal |
| 5 View recent log | Show the last 20 log lines |
| 6 Rotate | Compress logs and old history, and delete files older than 30 days |

You must poll (1 or 2) before you can generate a report. Otherwise you get "No delay history".

You can also skip the menu: `./tracker.sh poll`, `./tracker.sh report [YYYY-MM-DD]`, `./tracker.sh rotate`, `./tracker.sh all`.

## 4. Use your own data

Edit `config.conf`:

| Setting | Meaning | Default |
|---|---|---|
| `TIMETABLE` | Your timetable CSV | `timetable.csv` |
| `FEED_FILE` | Path to the live feed JSON file on this computer | `sample_feed.json` |
| `ON_TIME_LIMIT` | On time if delay ≤ this many minutes | 5 |
| `DELAY_THRESHOLD` | Flag a vehicle if delay > this | 15 |
| `ALERT_THRESHOLD` | Alert a route if its average delay ≥ this | 20 |
| `RETENTION_DAYS` | Days to keep logs, history and reports | 30 |

**Timetable CSV.** The first row is the header. Times are `HH:MM`:

```
route_id,trip_id,stop_id,scheduled_arrival
R1,T101,S1,08:00
```

**Feed JSON.** It must have this shape:

```json
{"updates": [{"trip_id": "T101", "stop_id": "S1", "actual_arrival": "08:18"}]}
```

Updates are matched to the timetable by `trip_id` + `stop_id`. Updates with no match are ignored. Values must not contain spaces.

The tracker only reads this file. It doesn't download anything. For live data, something else has to keep `FEED_FILE` up to date, for example your transit provider's export or a separate download job.

## 5. Run automatically (optional)

1. Open `tracker.cron` and replace `/path/to/project` with this folder's full path (`pwd` shows it).
2. Install it:

   ```bash
   crontab tracker.cron
   ```

   This **replaces** any cron jobs you already have. If you have some, add the lines with `crontab -e` instead.

This polls every 5 minutes, builds the report at 23:55 and rotates at 23:59. On macOS, cron may need Full Disk Access (System Settings → Privacy & Security → Full Disk Access → add `/usr/sbin/cron`).

## 6. Where things go

These folders are created automatically:

- `history/`: every delay reading per day (`delays_DATE.csv`) and which routes were alerted
- `reports/`: `report_DATE.csv` and `report_DATE.html`
- `logs/`: `tracker.log` (rotated to `tracker_DATE.log.gz`)
- `data/`: temporary working files

To reset, delete them: `rm -rf data history reports logs`.

## 7. Troubleshooting

| Message | Fix |
|---|---|
| `No delay history for DATE` | Run option 1 or 2 first. There's no data for that date yet |
| `Feed read or parse failed` | Check `FEED_FILE`: the file must exist and contain JSON in the format above, with every update having all three fields |
| `Cannot read timetable` | Check the `TIMETABLE` path in `config.conf` |
| `Permission denied` | Run `chmod +x tracker.sh` |
| Menu doesn't appear | Run it directly in a terminal. Piped or cron runs show usage instead |
