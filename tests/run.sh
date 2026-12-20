#!/bin/bash
# Tests scripts/run.sh and scripts/install-gitleaks.sh with stand-in tools
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
failed=0

# run <description> <tools> <scan exit code> <layers> <fail-on>: sets $code, $log and $out
run() {
  dir="$(mktemp -d)"
  mkdir "$dir/bin"
  for tool in $2; do
    printf '#!/bin/sh\n' > "$dir/bin/$tool"
    chmod +x "$dir/bin/$tool"
  done
  # Writes the reports of ApeGuard 1.0.0, with the start of a secret
  cat > "$dir/bin/apeguard" <<'SH'
#!/bin/bash
while [ $# -gt 0 ]; do [ "$1" = --output-dir ] && out="$2"; shift; done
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

run "no Gitleaks is an error" "" 0 secrets never
check [ "$code" -ne 0 ]
check has "$log" "::error::The 'secrets' layer needs Gitleaks"

run "a clean scan passes with a score" "gitleaks" 0 secrets high
check [ "$code" -eq 0 ]
check has "$out" "overall_score=1200"
check has "$out" "findings_count=1"

run "reports don't hold secrets" "gitleaks" 0 secrets never
check lacks "$(cat "$dir"/reports/*)" "made-up-secret"
check python3 -m json.tool "$dir/reports/apeguard-report.json" /dev/null
check has "$(cat "$dir/reports/apeguard-report.sarif")" '"ruleId": "a"'
check lacks "$(cat "$dir/reports/apeguard-report.sarif")" "null"

run "fail-on fails the action, after the outputs" "gitleaks" 1 secrets high
check [ "$code" -eq 1 ]
check has "$out" "findings_count=1"

run "a missing tool gives a warning and no score" "gitleaks" 0 secrets,sast never
check [ "$code" -eq 0 ]
check has "$log" "::warning::The 'sast' layer needs semgrep"
check has "$out" "overall_score=not scored"

run "a missing tool fails a gate" "gitleaks" 0 secrets,sast high
check [ "$code" -eq 2 ]

run "only unknown layers is an error" "gitleaks" 0 nothing never
check [ "$code" -ne 0 ]

# A Gitleaks download that was tampered with
name="a wrong checksum is an error"
dir="$(mktemp -d)"
mkdir "$dir/bin"
cat > "$dir/bin/curl" <<'SH'
#!/bin/bash
while [ $# -gt 0 ]; do [ "$1" = -o ] && echo tampered > "$2"; shift; done
SH
chmod +x "$dir/bin/curl"
code=0
log="$(PATH="$dir/bin:$PATH" INSTALL_DIR="$dir/install" GITHUB_PATH="$dir/path" \
  "$root/scripts/install-gitleaks.sh" 2>&1)" || code=$?
out=""
check [ "$code" -ne 0 ]
check has "$log" "doesn't match its checksum"
check [ ! -e "$dir/install/gitleaks" ]

exit "$failed"
