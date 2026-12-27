#!/usr/bin/env bash
# Run two-client scenarios on Windows from Git Bash / MSYS2. Exits 0 only if all passed.
#
#   bash scripts/run_pair_gitbash.sh                    # the default set
#   bash scripts/run_pair_gitbash.sh pair_pvp_blind     # just these
#
# Needs a running server that MultiplayerAPI's config.lua points at, and Lovely, Steamodded,
# MultiplayerAPI, this mod and the Dev mod installed. It never starts or stops the server.
# Does not support scenarios that kill a client (pair_disconnect with BMP_AWAY=crash or quit).
# Roles are host and guest, unless the scenario has a `-- roles: a b c` line.
# Env: BALATRO_DIR, BALATRO_SAVE_DIR, SCENARIO_TIMEOUT (seconds per scenario, default 420),
# LOAD_TIMEOUT (seconds for one game to load, default 90),
# PAIR_OUT (a folder that also gets each scenario's screenshots, results and logs).
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
SAVE_DIR="${BALATRO_SAVE_DIR:-$APPDATA/Balatro}"
GAME_DIR="${BALATRO_DIR:-/c/Program Files (x86)/Steam/steamapps/common/Balatro}"
LOGS="$SAVE_DIR/Mods/lovely/log"
TIMEOUT="${SCENARIO_TIMEOUT:-420}"
LOAD_TIMEOUT="${LOAD_TIMEOUT:-90}"
ROLES=(host guest)
OUT="${PAIR_OUT:-}"
pids=()

die() {
  printf 'pair: %s\n' "$*" >&2
  exit 1
}

running() { tasklist 2>/dev/null | grep -qi '^balatro\.exe'; }

# Stop only the games this script started.
cleanup() {
  local pid
  for pid in ${pids[@]+"${pids[@]}"}; do kill -KILL "$pid" 2>/dev/null || true; done
  pids=()
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# The log of one run id, once the game wrote its START line.
# The id must end there: a role can be the start of another ("guest", "guest2").
log_of() { grep -lE "BMP_SCENARIO START $1 run=${2//./[.]}([^A-Za-z0-9_-]|\$)" "$LOGS"/*.log 2>/dev/null | tail -1 || true; }

results_of() { grep -o 'BMP_SCENARIO .*' "$1" | tr -d '\r' | sed 's/[[:space:]]*$//' || true; }

# Every game empties Lovely's shared dump folder when it starts and fills it while it loads.
# Two games loading at once can crash Lovely ("Failed to recursively delete dump directory"),
# so the next one opens only after this one has loaded, or has already failed.
wait_loaded() {
  local role="$1" name="$2" dir="$3" second log
  for ((second = 0; second < LOAD_TIMEOUT; second++)); do
    [[ -e "$dir/loaded.$role" ]] && return 0
    log="$(log_of "MultiplayerPvP:$name" "${dir##*/}-$role")"
    if [[ -n "$log" ]] && grep -q 'BMP_SCENARIO DONE ' "$log"; then return 0; fi
    sleep 1
  done
  die "$role did not finish loading in ${LOAD_TIMEOUT}s; look for an error window from the game"
}

run_one() {
  local name="$1" dir id role log second done_count failed=0
  [[ "$name" =~ ^[A-Za-z0-9_-]+$ && -f "$REPO/tests/scenarios/$name.lua" ]] || die "no scenario $name"
  if running; then die "close every Balatro window first"; fi
  read -r -a ROLES <<<"$(sed -n 's/^-- roles: *//p' "$REPO/tests/scenarios/$name.lua" | tr -d '\r' | head -1)"
  [[ ${#ROLES[@]} -gt 0 ]] || ROLES=(host guest)
  dir="$(mktemp -d)"
  id="${dir##*/}"
  printf '\n== %s\n' "$name"
  for role in "${ROLES[@]}"; do
    (
      cd "$GAME_DIR"
      BMP_SCENARIO="MultiplayerPvP:$name" BMP_SCENARIO_QUIT=1 BMP_SCENARIO_RUN_ID="$id-$role" \
        BMP_IMPERSONATE_NAME="pair-$role-${id##*.}" BMP_ROLE="$role" BMP_ROLES="${ROLES[*]}" \
        BMP_PAIR_DIR="$(cygpath -m "$dir")" exec ./Balatro.exe
    ) >"$dir/$role.launch.log" 2>&1 &
    pids+=($!)
    sleep 2 # Lovely names logs by the second; same-second launches share one file.
    wait_loaded "$role" "$name" "$dir"
  done

  for ((second = 0; second < TIMEOUT; second++)); do
    done_count=0
    for role in "${ROLES[@]}"; do
      log="$(log_of "MultiplayerPvP:$name" "$id-$role")"
      if [[ -n "$log" ]] && grep -q 'BMP_SCENARIO DONE ' "$log"; then done_count=$((done_count + 1)); fi
    done
    [[ "$done_count" -eq "${#ROLES[@]}" ]] && break
    sleep 1
  done
  for ((second = 0; second < 20; second++)); do running || break; sleep 1; done
  cleanup

  for role in "${ROLES[@]}"; do
    log="$(log_of "MultiplayerPvP:$name" "$id-$role")"
    if [[ -z "$log" ]]; then
      printf '%s | no log: the game did not start the scenario\n' "$role"
      failed=1
      continue
    fi
    results_of "$log" >"$dir/$role.results"
    grep -E ' (PASS|FAIL|DONE) ' "$dir/$role.results" | sed "s/^BMP_SCENARIO/$role |/" || true
    if ! grep -Eq '^BMP_SCENARIO DONE pass=[1-9][0-9]* fail=0$' "$dir/$role.results"; then
      printf '%s | log: %s\n' "$role" "$log"
      failed=1
    fi
    grep '^BMP_SCENARIO STATE ' "$dir/$role.results" >"$dir/$role.state" || true
  done
  if [[ "$failed" -eq 0 ]]; then
    for role in "${ROLES[@]:1}"; do
      if ! diff -u "$dir/${ROLES[0]}.state" "$dir/$role.state"; then
        printf 'the games of %s and %s disagree\n' "${ROLES[0]}" "$role"
        failed=1
      fi
    done
  fi
  if [[ -n "$OUT" ]]; then
    mkdir -p "$OUT/$name"
    cp "$dir"/* "$OUT/$name/" 2>/dev/null || true
    for role in "${ROLES[@]}"; do
      log="$(log_of "MultiplayerPvP:$name" "$id-$role")"
      if [[ -n "$log" ]]; then cp "$log" "$OUT/$name/$role.lovely.log"; fi
    done
  fi
  printf 'screenshots and results: %s\n' "$dir"
  return "$failed"
}

[[ -f "$GAME_DIR/Balatro.exe" ]] || die "no Balatro.exe in $GAME_DIR; set BALATRO_DIR"
[[ -d "$SAVE_DIR/Mods" ]] || die "no Mods folder in $SAVE_DIR"

[[ $# -gt 0 ]] || set -- pair_pvp_blind pair_pause_votes pair_end_screen_leave
summary=()
status=0
for name in "$@"; do
  if (run_one "$name"); then summary+=("PASS $name"); else summary+=("FAIL $name"); status=1; fi
done
printf '\n== Summary\n'
printf '%s\n' "${summary[@]}"
exit "$status"
