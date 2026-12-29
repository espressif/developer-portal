#!/usr/bin/env bash
# Reproduce job 104847651 without publishing its output.
set -euo pipefail

snapshot() {
  local file
  for file in /sys/fs/cgroup/memory.{max,current,peak,events} \
              /sys/fs/cgroup/memory/memory.{limit_in_bytes,usage_in_bytes,max_usage_in_bytes,failcnt,oom_control}; do
    if [[ -r $file ]]; then
      echo "$file"
      cat "$file"
    fi
  done
}

if [[ ${1:-} == --snapshot ]]; then
  snapshot
  exit
fi

build() (
  mode=$1
  # Keep generated images, HTTP caches and output separate between trials.
  export HUGO_CACHEDIR="$work/$mode/cache" HUGO_RESOURCEDIR="$work/$mode/resources"
  export HUGO_PUBLISHDIR="$work/$mode/public"
  if [[ $mode == tuned ]]; then
    export GOMEMLIMIT="${TEST_MEMORY_LIMIT:-$budget}" GOMAXPROCS=2 HUGO_MEMORYLIMIT=0.5
  fi
  echo "$mode: GOMEMLIMIT=${GOMEMLIMIT:-unset} GOMAXPROCS=${GOMAXPROCS:-unset} HUGO_MEMORYLIMIT=${HUGO_MEMORYLIMIT:-unset}"
  snapshot
  SECONDS=0
  hugo --gc --minify --environment staging --baseURL "${DOCS_PREVIEW_URL_BASE}/${CI_COMMIT_REF_SLUG}" &
  pid=$!
  peak=0
  next_report=10
  while kill -0 "$pid" 2>/dev/null; do
    # The process may exit between kill -0 and reading its status.
    if read -r rss hwm < <(awk '
      /^VmRSS:/ { rss = $2 }
      /^VmHWM:/ { hwm = $2 }
      END { if (rss && hwm) print rss, hwm }
    ' "/proc/$pid/status" 2>/dev/null); then
      if (( hwm > peak )); then peak=$hwm; fi
      if (( SECONDS >= next_report )); then
        awk -v mode="$mode" -v elapsed="$SECONDS" -v rss="$rss" -v peak="$peak" '
          BEGIN { printf "%s: elapsed=%ds rss=%.1fMiB peak_rss=%.1fMiB\n", mode, elapsed, rss/1024, peak/1024 }
        '
        next_report=$((next_report + 10))
      fi
    fi
    sleep 1
  done
  rc=0
  wait "$pid" || rc=$?
  echo "$mode: exit=$rc elapsed=${SECONDS}s sampled_peak_rss=${peak}KiB"
  snapshot
  exit "$rc"
)

echo "Runner $CI_RUNNER_ID"
hugo version
snapshot
# Use 75% of a smaller container limit, with a 3 GiB ceiling.
budget=3GiB
for file in /sys/fs/cgroup/memory.max /sys/fs/cgroup/memory/memory.limit_in_bytes; do
  if [[ -r $file ]]; then
    limit=$(cat "$file")
    if [[ $limit =~ ^[0-9]+$ ]] && (( limit < 4294967296 )); then
      budget="$((limit / 4 * 3))B"
    fi
    break
  fi
done

revision=205bf2637ff5dfce00cfd305c12c3d39f6e749ce
work=$(mktemp -d)
git fetch --depth=1 origin "$revision"
git worktree add --detach "$work/site" "$revision"
cd "$work/site"
git submodule update --init --recursive --depth 20

# Continue after a killed Hugo process if the job shell survived.
baseline=0
tuned=0
build baseline || baseline=$?
build tuned || tuned=$?
echo "Exit codes: baseline=$baseline tuned=$tuned"
(( baseline == 0 && tuned == 0 ))
