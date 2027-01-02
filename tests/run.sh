#!/bin/bash
# Tests the scripts with stand-in tools
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
failed=0

# run <description> <tools> <scan exit code> <layers> <fail-on> [<baseline>]: sets $code, $log
# and $out. The reports folder already has a report of an earlier step.
run() {
  dir="$(mktemp -d)"
  mkdir "$dir/bin" "$dir/reports" "$dir/tmp"
  echo earlier > "$dir/reports/apeguard-report.json"
  for tool in $2; do
    printf '#!/bin/sh\n' > "$dir/bin/$tool"
    chmod +x "$dir/bin/$tool"
  done
  # Writes the reports of ApeGuard 1.0.0, with the start of a secret
  cat > "$dir/bin/apeguard" <<'SH'
#!/bin/bash
while [ $# -gt 0 ]; do
  [ "$1" = --output-dir ] && out="$2"
  [ "$1" = --baseline ] && echo "baseline: $(cat "$2")"
  shift
done
[ "$STUB_EXIT" = 3 ] && exit 3
fix='Check git history: `git log --all -p -S \"made-up-secret\"`'
echo "{\"scorecard\":{\"overall_score\":1200},\"findings\":[{\"remediation\":\"$fix\"}]}" > "$out/apeguard-report.json"
echo "$fix" > "$out/technical-report.md"
echo '{"runs":[{"results":[{"ruleId":"a","region":null}]}]}' > "$out/apeguard-report.sarif"
echo '{"snippet":"made-up-secret"}' > "$out/found_findings.jsonl"
exit "$STUB_EXIT"
SH
  chmod +x "$dir/bin/apeguard"
  code=0
  PATH="$dir/bin:/usr/bin:/bin" STUB_EXIT="$3" LAYERS="$4" FAIL_ON="$5" FORMAT=sarif \
    BASELINE="${6:+$dir/$6}" TMPDIR="$dir/tmp" \
    APEGUARD_BIN=apeguard OUTPUT_DIR="$dir/reports" GITHUB_OUTPUT="$dir/out" \
    "$root/scripts/run.sh" > "$dir/log" 2>&1 || code=$?
  log="$(cat "$dir/log")"
  out="$(cat "$dir/out" 2>/dev/null || true)"
  name="$1"
}

check() { # <condition...>
  if "$@"; then echo "ok    $name"; else
    echo "FAIL  $name (exit code $code)"; echo "$log"; echo "$out"; failed=1
  fi
}
# shellcheck disable=SC2329 # called through check
has() { case "$1" in *"$2"*) ;; *) return 1 ;; esac; }
# shellcheck disable=SC2329
lacks() { ! has "$@"; }

run "no secrets scanner is an error" "" 0 secrets never
check [ "$code" -ne 0 ]
check has "$log" "::error::The 'secrets' layer needs Betterleaks"

run "a clean scan passes with a score" "betterleaks" 0 secrets high
check [ "$code" -eq 0 ]
check has "$out" "overall_score=1200"
check has "$out" "findings_count=1"

run "Gitleaks for an older ApeGuard is enough" "gitleaks" 0 secrets high
check [ "$code" -eq 0 ]

run "reports don't hold secrets" "betterleaks" 0 secrets never
check lacks "$(cat "$dir"/reports/*)" "made-up-secret"
check python3 -m json.tool "$dir/reports/apeguard-report.json" /dev/null
check has "$(cat "$dir/reports/apeguard-report.sarif")" '"ruleId": "a"'
check lacks "$(cat "$dir/reports/apeguard-report.sarif")" "null"

run "fail-on fails the action, after the outputs" "betterleaks" 1 secrets high
check [ "$code" -eq 1 ]
check has "$out" "findings_count=1"

run "a missing tool gives a warning and no score" "betterleaks" 0 secrets,sast never
check [ "$code" -eq 0 ]
check has "$log" "::warning::The 'sast' layer needs semgrep"
check has "$out" "overall_score=not scored"

run "a missing tool fails a gate" "betterleaks" 0 secrets,sast high
check [ "$code" -eq 2 ]

run "a report of an earlier step isn't used when the scan fails" "betterleaks" 3 secrets high
check [ "$code" -ne 0 ]
check has "$log" "ApeGuard wrote no report"

run "the report of an earlier step can be the baseline" "betterleaks" 0 secrets high reports/apeguard-report.json
check [ "$code" -eq 0 ]
check has "$log" "baseline: earlier"
check [ -z "$(ls "$dir/tmp")" ]

run "a baseline that isn't there is an error" "betterleaks" 0 secrets high nowhere.json
check [ "$code" -ne 0 ]
check has "$log" "::error::There is no baseline"

run "a baseline without fail-on is an error" "betterleaks" 0 secrets never reports/apeguard-report.json
check [ "$code" -ne 0 ]
check has "$log" "::error::'baseline' has no effect without 'fail-on'"

run "a fail-on that doesn't exist is an error" "betterleaks" 0 secrets hihg
check [ "$code" -ne 0 ]
check has "$log" "::error::'fail-on' is 'hihg'"

run "only unknown layers is an error" "betterleaks" 0 nothing never
check [ "$code" -ne 0 ]

# A scanner download that was tampered with. ApeGuard says which scanner it uses
for tool in Betterleaks Gitleaks; do
  name="a wrong checksum of $tool is an error"
  dir="$(mktemp -d)"
  mkdir "$dir/bin"
  cat > "$dir/bin/curl" <<'SH'
#!/bin/bash
while [ $# -gt 0 ]; do [ "$1" = -o ] && echo tampered > "$2"; shift; done
SH
  printf '#!/bin/sh\necho "  x %s: not found"\n' "$tool" > "$dir/bin/apeguard"
  chmod +x "$dir/bin/curl" "$dir/bin/apeguard"
  code=0
  log="$(PATH="$dir/bin:$PATH" INSTALL_DIR="$dir/install" GITHUB_PATH="$dir/path" \
    "$root/scripts/install-secrets-scanner.sh" 2>&1)" || code=$?
  out=""
  check [ "$code" -ne 0 ]
  check has "$log" "The $tool download doesn't match its checksum"
  check [ ! -e "$dir/install" ]
done

# install <checksum>: installs a made-up ApeGuard that has this checksum in its release
install() {
  dir="$(mktemp -d)"
  mkdir "$dir/bin"
  cat > "$dir/bin/curl" <<'SH'
#!/bin/bash
while [ $# -gt 0 ]; do [ "$1" = -o ] && out="$2"; shift; done
case "$out" in
  *.sha256) echo "$STUB_SHA256  dist/apeguard-some-platform" > "$out" ;;
  *) printf '#!/bin/sh\necho stand-in\n' > "$out" ;;
esac
SH
  chmod +x "$dir/bin/curl"
  code=0
  log="$(PATH="$dir/bin:$PATH" STUB_SHA256="$1" INSTALL_DIR="$dir/install" \
    GITHUB_PATH="$dir/path" GITHUB_ENV="$dir/env" "$root/scripts/install.sh" 2>&1)" || code=$?
}

name="ApeGuard with the right checksum is installed"
sha256() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi; }
right="$(printf '#!/bin/sh\necho stand-in\n' | sha256)"
install "${right%% *}"
check [ "$code" -eq 0 ]
check [ -x "$dir/install/apeguard" ]

name="ApeGuard with a wrong or empty checksum is an error"
for wrong in 0123 ""; do
  install "$wrong"
  check [ "$code" -ne 0 ]
  check has "$log" "doesn't match its checksum"
  check [ ! -e "$dir/install/apeguard" ]
done

exit "$failed"
