#!/bin/bash
# Replays Wi-Fi state sequences through the watcher with a simulated clock and checks what it
# logs and when it tries to rejoin. Touches nothing real: no pmset, no Wi-Fi, no keychain,
# settings in a temp folder.
set -u
ROOT="$(cd "$(dirname "$0")" && pwd)"
TM="$ROOT/src/bin/travel-mode"
pass=0; fail=0

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

run() { # $1 = name, $2 = comma list of Wi-Fi states (one per 10 s check), $3 = saved hotspot name
        # ("" = none), $4 = what a join attempt answers ("<exit code>:<message>"), $5 = 6 if the
        # saved password can't be read, 7 if the hotspot refused it at the last join
  local dir="$TMP/$1"; mkdir -p "$dir"
  local n; n=$(echo "$2" | awk -F, '{print NF}')
  TM_TEST=1 TM_TEST_WIFI="$2" TM_TEST_HOTSPOT="${3:-}" TM_TEST_JOIN="${4:-0:joined}" TM_TEST_HOTSPOT_CODE="${5:-0}" \
    TM_TEST_TICKS=$((n * 5)) TM_CONF_DIR="$dir" TM_LOG="$dir/log" "$TM" _watch
  LOGFILE="$dir/log"
}

ok() { if eval "$2"; then pass=$((pass + 1)); echo "  ok   $1"; else fail=$((fail + 1)); echo "  FAIL $1"; fi; }

check() { # $1 = description, $2 = expected count, $3 = pattern
  local got; got=$(grep -c -- "$3" "$LOGFILE" 2>/dev/null || true); got=${got:-0}
  if [ "$got" = "$2" ]; then pass=$((pass + 1)); echo "  ok   $1"
  else fail=$((fail + 1)); echo "  FAIL $1 (expected $2, got $got)"; sed 's/^/       | /' "$LOGFILE" 2>/dev/null; fi
}

seq_of() { local out="" i; for i in $(seq 1 "$2"); do out="$out,$1"; done; echo "${out#,}"; }

echo "1. No hotspot saved: a drop is only logged (macOS rejoins after 5 minutes)"
run drop "hotspot,hotspot,$(seq_of none 30),hotspot"
check "logs the disconnect once"           1 "Wi-Fi disconnected (was: hotspot)"
check "logs the recovery and how long"     1 "back on the hotspot after 300 s"
check "never tries to join anything"       0 "rejoin"
check "nothing else in the log"            2 "."

echo "2. No hotspot saved, long outage: one line, not one per check"
run long "hotspot,$(seq_of none 60)"
check "logs the disconnect once"           1 "Wi-Fi disconnected"
check "nothing else in the log"            1 "."

echo "3. Hotspot saved, but the iPhone has stopped broadcasting for 5 minutes"
run absent "hotspot,hotspot,$(seq_of none 30),hotspot" "MyPhone" "4:MyPhone isn't in range."
check "logs the disconnect once"           1 "Wi-Fi disconnected (was: hotspot)"
check "first try 10 s after the drop"      1 "rejoin attempt 1: MyPhone isn't in range."
check "tries every 30 s (10 tries)"        10 "rejoin attempt"
check "logs the recovery"                  1 "back on the hotspot after 300 s"

echo "4. Hotspot saved, long outage: backs off to every 2 minutes after 10 tries"
run backoff "hotspot,$(seq_of none 60)" "MyPhone" "4:MyPhone isn't in range."
# lost at check 2; tries at +10 s, then every 30 s up to try 10 (+280 s), then every 120 s until +590 s: tries 11 and 12
check "12 tries in 10 minutes"             12 "rejoin attempt"

echo "5. Hotspot saved and in range: joins it on the first try"
run rejoin "hotspot,none,none,hotspot,hotspot" "MyPhone"
check "one attempt"                        1 "rejoin attempt"
check "says it joined"                     1 "rejoin attempt 1: joined the saved hotspot"
check "logs the recovery"                  1 "back on the hotspot after 20 s"

echo "6. A second drop starts counting again"
run twice "hotspot,none,none,hotspot,none,none,hotspot" "MyPhone"
check "attempt 1, twice"                   2 "rejoin attempt 1: joined"
check "no attempt 2"                       0 "rejoin attempt 2"

echo "7. macOS picks another saved network after the drop: leave it alone"
run other "hotspot,none,other,other,other,other" "MyPhone"
check "logs the other network"             1 "now on: other"
check "no attempts once on it"             0 "rejoin attempt"

echo "8. You turn Wi-Fi off: leave it alone"
run off "hotspot,off,off,off,off,off" "MyPhone"
check "logs it once"                       1 "now on: off"
check "no attempts"                        0 "rejoin attempt"

echo "9. Wi-Fi drops on another network: the saved hotspot is the fallback"
run fallback "other,none,none,none" "MyPhone"
check "logs the disconnect"                1 "Wi-Fi disconnected (was: other)"
check "tries the saved hotspot"            1 "rejoin attempt 1: joined"

echo "10. Watcher starts with no network: tries the saved hotspot, nothing else to report"
run start "none,none,none" "MyPhone" "4:MyPhone isn't in range."
check "one attempt"                        1 "rejoin attempt 1"
check "nothing else in the log"            1 "."

echo "11. An open network is using the hotspot's name: the refusal is logged, nothing is joined"
run lookalike "hotspot,$(seq_of none 6)" "MyPhone" "5:Not joining MyPhone: a network without a password is using that name."
check "logs the refusal each try"          2 "Not joining MyPhone"
check "never says joined"                  0 "joined"

echo "12. The saved password can't be read after an update: say so once, don't try"
run unreadable "hotspot,$(seq_of none 12)" "MyPhone" "" 6
check "one line asking to save it again"   1 "can't read the saved hotspot password"
check "no attempts"                        0 "rejoin attempt"

echo "13. The hotspot refused the saved password: says so each try, and tries only every 2 minutes"
run refused "hotspot,$(seq_of none 60)" "MyPhone" "7:MyPhone refused the saved password. Enter it again in Travel Mode." 7
check "says the password was refused"      5 "rejoin attempt [0-9]*: MyPhone refused the saved password"
check "5 tries in 10 minutes"              5 "rejoin attempt"

echo "14. Control characters in a join message never reach the log"
run ctl "hotspot,none,none" "MyPhone" $'1:Evil\e]0;owned\a\e[2Jmessage'
ok "log has no control characters" '! LC_ALL=C grep -q "[[:cntrl:]]" "$LOGFILE"'
check "the message is still logged"        1 "rejoin attempt 1: Evil"

echo "15. The launchd file stays valid when the app sits in a folder with & < > in its name"
mkdir -p "$TMP/R&D <Tools>" "$TMP/home"
cp "$TM" "$TMP/R&D <Tools>/travel-mode"
HOME="$TMP/home" TM_TEST=1 /bin/bash "$TMP/R&D <Tools>/travel-mode" _plist >/dev/null
P="$TMP/home/Library/LaunchAgents/io.github.ahendraatmaja.mac-travel-mode.lid-lock.plist"
ok "plist is valid" '/usr/bin/plutil -lint -s "$P"'
ok "plist runs the right file" '[ "$(/usr/bin/plutil -extract ProgramArguments.1 raw -o - "$P")" = "$(cd "$TMP/R&D <Tools>" && pwd -P)/travel-mode" ]'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
