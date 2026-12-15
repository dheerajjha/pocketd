#!/usr/bin/env bash
# Checks what Pocketd does with iOS's crash, hang and exit reports: what may be
# sent, that each report goes once, and that the Share Usage Data switch is
# obeyed.
#
#   scripts/check-crash-reporting.sh            # run the checks
#   scripts/check-crash-reporting.sh --mutate   # break each rule, one at a time,
#                                               # and see that a check notices
#
# The checks are package tests (SystemReportTests and
# CrashReportingSourceTests), so `make test` and CI run them too. What this adds
# is proof that they ran. `swift test` exits 0 when a filter matches nothing,
# and the test that compares the app against Apple's own list of exit counts is
# skipped where there is no iOS SDK to read it from. Both are failures here.
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Runs the two suites on the package at $1. Leaves the names of the tests that
# failed in $WORK/failed, and returns 2 when the run proves nothing.
run_checks() {
    swift test --package-path "$1" --filter 'SystemReport|CrashReportingSource' > "$WORK/log" 2>&1 || true
    if ! grep -qE 'Test run with [1-9][0-9]* tests? in' "$WORK/log"; then
        echo "No test ran:"
        { grep -E 'error:' "$WORK/log" || tail -5 "$WORK/log"; } | cut -c1-300 | head -10
        return 2
    fi
    if ! grep -qE 'Test "every exit count Apple declares[^"]*" (passed|failed)' "$WORK/log"; then
        echo "The check against Apple's SDK was skipped. Select an Xcode with the iOS SDK."
        return 2
    fi
    sed -nE 's/^✘ Test "([^"]*)".* failed after .*/\1/p' "$WORK/log" | sort -u > "$WORK/failed"
}

# Breaks one rule in the copy, expects the named test to fail, and puts it back.
#   mutant <file> <text to replace> <replacement> <start of the test's name>
mutant() {
    local file="$COPY/$1"
    cp "$file" "$WORK/original"
    OLD="$2" NEW="$3" /usr/bin/python3 - "$file" <<'PY'
import os, pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
old = os.environ["OLD"]
if text.count(old) != 1:
    sys.exit(f"{path.name}: expected once, found {text.count(old)} times: {old!r}")
path.write_text(text.replace(old, os.environ["NEW"]), encoding="utf-8")
PY
    run_checks "$COPY"
    cp "$WORK/original" "$file"
    if grep -qF "$4" "$WORK/failed"; then
        echo "  caught   $4"
    else
        echo "  MISSED   $4 (failed instead: $(paste -sd ';' "$WORK/failed"))"
        MISSED=1
    fi
}

case "${1:-}" in
"")
    run_checks .
    if [ -s "$WORK/failed" ]; then
        echo "FAILED:"
        sed 's/^/  /' "$WORK/failed"
        exit 1
    fi
    grep -oE 'Test run with .*' "$WORK/log"
    ;;
--mutate)
    COPY="$WORK/copy"
    MISSED=0
    mkdir -p "$COPY"
    cp -R Package.swift Sources Tests App "$COPY/"
    run_checks "$COPY"
    [ ! -s "$WORK/failed" ] || { echo "The checks fail before anything is broken:"; cat "$WORK/failed"; exit 1; }
    REPORTS=Sources/PocketdKit/Analytics/SystemReports.swift
    RUNTIME=Sources/PocketdKit/Analytics/ProductAnalytics.swift
    READER=App/Sources/Analytics/CrashReporting.swift
    SWITCH=App/Sources/State/AppModel+Analytics.swift
    mutant "$RUNTIME" 'report.start >= since' 'true' 'with the switch off'
    mutant "$RUNTIME" 'defaults.set(isUpdate ? now : .distantPast' 'defaults.set(Date.distantPast' "an update doesn't send"
    mutant "$RUNTIME" 'record(report.event, consent: consent, now: now)' \
        'defaults.set(sent + [report.key], forKey: key); record(report.event, consent: consent, now: now)' \
        'a report is remembered only after'
    mutant "$RUNTIME" '.suffix(Self.rememberedReports)' '.prefix(Self.rememberedReports)' 'what is remembered is bounded'
    mutant "$REPORTS" '|\(index)|\(detail)' '|\(detail)' 'two crashes that only look alike'
    mutant "$REPORTS" '($0["threadAttributed"] as? Bool) == true' '($0["threadAttributed"] as? Bool) == false' 'the crashed thread is read'
    mutant "$REPORTS" 'if depth < Self.frameLimit {' 'if true {' 'a long stack keeps'
    mutant "$REPORTS" 'guard longer.count <= Self.characterLimit else { break }' '' 'the list of frames is cut'
    mutant "$REPORTS" '"._-+".contains(character)' '"._-+/ ".contains(character)' 'nothing a report could smuggle in'
    mutant "$REPORTS" 'Set<Background> = [.normal, .memoryPressure]' 'Set<Background> = [.normal]' 'exits are counted by reason'
    mutant "$READER" '.taskTimeout: Int(background.cumulativeBackgroundTaskAssertionTimeoutExitCount),' '' 'every exit count Apple declares'
    mutant "$READER" 'build: metaData.applicationBuildVersion' 'build: "\(Bundle.main.infoDictionary ?? [:])"' 'a report is filed under'
    mutant "$READER" 'ending: CrashEnding(sentence: crash.terminationReason)' \
        'ending: CrashEnding(sentence: crash.exceptionReason?.composedMessage)' "Apple's text is read only"
    mutant "$READER" 'func didReceive(_ payloads: [MXMetricPayload]) {' \
        'func didReceiveMetrics(_ payloads: [MXMetricPayload]) {' "both of MetricKit's callbacks"
    mutant "$SWITCH" 'guard analyticsConsent.permitsSending, !(analytics is NoAnalytics) else {' \
        'guard !(analytics is NoAnalytics) else {' 'crash reports follow the switch'
    [ "$MISSED" = 0 ] || exit 1
    echo "Every broken rule was caught."
    ;;
*)
    echo "usage: $0 [--mutate]" >&2
    exit 2
    ;;
esac
