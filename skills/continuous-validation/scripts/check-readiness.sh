#!/usr/bin/env bash
# Reads the readiness verdict of a replay report, or of the latest run of a
# Speedscale schedule, and exits on it, so a CI job or an agent's recurring
# task can act on a verdict the schedule itself does not alert on.
#
# Usage: check-readiness.sh --schedule <schedule-id> [--wait <duration>] [--since <RFC 3339 UTC>]
#        check-readiness.sh --snapshot <snapshot-id> [--wait <duration>] [--since <RFC 3339 UTC>]
#        check-readiness.sh --report <report-id> [--wait <duration>]
#
#   --schedule   the latest run of a schedule that takes a fresh snapshot each
#                run, found by the name it gives that snapshot, cron-<id>
#   --snapshot   the latest replay of this snapshot, for a schedule that
#                replays one pinned snapshot
#   --report     this report
#   --wait 60m   keep checking until the run has a verdict, or the duration
#                passes. With --schedule or --snapshot, only runs that started
#                after --since (default: a minute ago) count.
#   --since      only consider runs that started at or after this time
#
# Exit codes:
#   0    Ready
#   1    Not ready
#   2    usage error, or speedctl or jq missing
#   3    no graded run: no report found, or the report has no readiness block
#        (speedctl older than v2.5.1281 does not print the block at all)
#   4    the run ended in Error or was canceled
#   124  still running or still grading when --wait ran out
#
# Prints one JSON object describing the run on stdout. Read-only.
set -euo pipefail

usage() {
  sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

schedule=""
snapshot=""
report=""
wait_for=""
since=""
while [ $# -gt 0 ]; do
  case "$1" in
    --schedule) [ $# -ge 2 ] || usage; schedule=$2; shift 2 ;;
    --snapshot) [ $# -ge 2 ] || usage; snapshot=$2; shift 2 ;;
    --report) [ $# -ge 2 ] || usage; report=$2; shift 2 ;;
    --wait) [ $# -ge 2 ] || usage; wait_for=$2; shift 2 ;;
    --since) [ $# -ge 2 ] || usage; since=$2; shift 2 ;;
    *) usage ;;
  esac
done
# exactly one of --schedule, --snapshot and --report
modes=0
for m in "$schedule" "$snapshot" "$report"; do [ -z "$m" ] || modes=$((modes + 1)); done
[ "$modes" -eq 1 ] || usage
subject="${schedule:+schedule $schedule}${snapshot:+snapshot $snapshot}${report:+report $report}"

for tool in speedctl jq; do
  command -v "$tool" >/dev/null 2>&1 || { echo "check-readiness: $tool is not installed" >&2; exit 2; }
done

seconds() {
  case "$1" in
    *h) echo $(( ${1%h} * 3600 )) ;;
    *m) echo $(( ${1%m} * 60 )) ;;
    *s) echo "${1%s}" ;;
    *[!0-9]*|"") echo "check-readiness: --wait takes a duration like 90s, 60m or 2h" >&2; exit 2 ;;
    *) echo "$1" ;;
  esac
}

deadline=0
if [ -n "$wait_for" ]; then
  budget=$(seconds "$wait_for")
  deadline=$(( $(date +%s) + budget ))
  # A run started by `put cron-job --run-now` begins a moment before this
  # script does, so look back a minute rather than miss it.
  if [ -z "$report" ] && [ -z "$since" ]; then
    since=$(jq -rn 'now - 60 | todate')
  fi
fi
interval=${CHECK_READINESS_INTERVAL:-30}

# The newest report that matches, as {reportId, status, startTime}, with the
# status as the report list names it (PASSED, MISSED_GOALS, ...).
latest_run() {
  if [ -n "$report" ]; then
    # One report: read it directly, so an old report is found too. The single
    # report carries the status as the dashboard shows it, so map it.
    speedctl get report "$report" 2>/dev/null \
      | jq -c --arg id "$report" '.report // empty | select(.status)
          | {reportId: $id, startTime: .startTime,
             status: ({"Passed": "PASSED", "Missed Goals": "MISSED_GOALS", "Error": "RPT_STATUS_ERROR",
                       "Canceled": "CANCELED"}[.status] // .status)}'
    return
  fi
  if [ -n "$snapshot" ]; then
    # The list filters by snapshot server-side, newest first.
    speedctl get reports --snapshot-id "$snapshot" --limit 50 2>/dev/null \
      | jq -c --arg since "$since" '
          [(.records // [])[] | select($since == "" or (.startTime // "") >= $since)]
          | sort_by(.startTime) | last // empty
          | {reportId: .Id, status: .status, startTime: .startTime}'
    return
  fi
  # The report list does not carry the cronJobID tag a schedule puts on its
  # reports, so a run is recognized by its snapshot: a schedule names every
  # snapshot it takes cron-<schedule id>. There is no server-side filter on
  # that name, so run this soon after the schedule's hour on a busy tenant.
  speedctl get reports --limit 200 2>/dev/null \
    | jq -c --arg name "cron-$schedule" --arg since "$since" '
        [(.records // [])[]
          | select(.scenarioName == $name)
          | select($since == "" or (.startTime // "") >= $since)]
        | sort_by(.startTime) | last // empty
        | {reportId: .Id, status: .status, startTime: .startTime}'
}

grade() {
  speedctl get report "$1" 2>/dev/null \
    | jq -c '.report.readiness // empty
        | {verdict, score, confidence, summary,
           families: [(.families // [])[] | {family, letter, role, blocks}]}'
}

while :; do
  run=$(latest_run || true)
  status=""
  if [ -n "$run" ]; then
    status=$(jq -r '.status // ""' <<<"$run")
    report_id=$(jq -r '.reportId' <<<"$run")
  fi

  case "$status" in
    RPT_STATUS_ERROR|CANCELED)
      jq -c '. + {verdict: null}' <<<"$run"
      exit 4 ;;
    PASSED|MISSED_GOALS)
      readiness=$(grade "$report_id" || true)
      verdict=""
      [ -z "$readiness" ] || verdict=$(jq -r '.verdict // ""' <<<"$readiness")
      case "$verdict" in
        READINESS_VERDICT_READY)
          jq -c --argjson r "$readiness" '. + $r' <<<"$run"; exit 0 ;;
        READINESS_VERDICT_NOT_READY)
          jq -c --argjson r "$readiness" '. + $r' <<<"$run"; exit 1 ;;
        READINESS_VERDICT_STILL_GRADING) ;;
        *)
          # A finished report with no readiness block will not grow one by waiting.
          jq -c '. + {verdict: null}' <<<"$run"
          echo "check-readiness: report $report_id has no readiness grade. A speedctl older than v2.5.1281 drops the grade from its output; check 'speedctl version' before concluding the report was not graded." >&2
          exit 3 ;;
      esac ;;
  esac

  if [ "$deadline" -eq 0 ]; then
    if [ -z "$run" ]; then
      echo "check-readiness: no report found for $subject" >&2
      exit 3
    fi
    jq -c '. + {verdict: null}' <<<"$run"
    exit 124
  fi
  if [ "$(date +%s)" -ge "$deadline" ]; then
    [ -z "$run" ] || jq -c '. + {verdict: null}' <<<"$run"
    echo "check-readiness: no verdict for $subject within $wait_for" >&2
    exit 124
  fi
  sleep "$interval"
done
