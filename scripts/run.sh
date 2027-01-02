#!/bin/bash
# ApeGuard GitHub Action — Scan Runner
# Executes the scan with the configured options and produces structured output.
set -euo pipefail

APEGUARD="${APEGUARD_BIN:-apeguard}"
SCAN_PATH="${SCAN_PATH:-.}"
LAYERS="${LAYERS:-secrets,sast,sca}"
FORMAT="${FORMAT:-sarif}"
FAIL_ON="${FAIL_ON:-never}"
BASELINE="${BASELINE:-}"
OUTPUT_DIR="${OUTPUT_DIR:-$RUNNER_TEMP/apeguard-reports}"

echo "::group::🔍 Running ApeGuard scan"
echo "  Path:   ${SCAN_PATH}"
echo "  Layers: ${LAYERS}"
echo "  Format: ${FORMAT}"

# ApeGuard skips a scanner that isn't installed. Say so, because no findings from
# a layer that didn't run look the same as a clean result.
UNCHECKED=""
require_tool() { # <layer> <tool>
  if ! command -v "$2" >/dev/null; then
    echo "::warning::The '$1' layer needs $2, which isn't installed, so it was not checked. Install $2 in an earlier step."
    UNCHECKED="${UNCHECKED} $1"
  fi
}

# Map human-readable layer names to layer numbers
# 1=secrets(Betterleaks, or Gitleaks in 2.2.0 and older)  2=SAST(Semgrep)  3=SCA(Trivy)  4=container  5=DAST(Nuclei)
LAYER_FLAGS=""
IFS=',' read -ra LAYER_LIST <<< "$LAYERS"
for layer in "${LAYER_LIST[@]}"; do
  case "$(echo "$layer" | tr '[:upper:]' '[:lower:]' | xargs)" in
    secrets)
      LAYER_FLAGS="${LAYER_FLAGS},1"
      if ! command -v betterleaks >/dev/null && ! command -v gitleaks >/dev/null; then
        echo "::error::The 'secrets' layer needs Betterleaks, which isn't installed."
        exit 1
      fi ;;
    sast) LAYER_FLAGS="${LAYER_FLAGS},2"; require_tool sast semgrep ;;
    sca) LAYER_FLAGS="${LAYER_FLAGS},3"; require_tool sca trivy ;;
    container) LAYER_FLAGS="${LAYER_FLAGS},4"; require_tool container trivy ;;
    dast) LAYER_FLAGS="${LAYER_FLAGS},5"; require_tool dast nuclei ;;
    *)        echo "⚠️  Unknown layer: $layer (valid: secrets, sast, sca, container, dast)" ;;
  esac
done

# Remove leading comma
LAYER_FLAGS="${LAYER_FLAGS#,}"
if [ -z "$LAYER_FLAGS" ]; then
  echo "::error::No valid layer in '${LAYERS}', so there is nothing to scan."
  exit 1
fi

# Build failure flag (array to avoid SC2086 word-splitting issues)
FAIL_ARGS=()
case "$FAIL_ON" in
  high)     FAIL_ARGS=(--fail-on high) ;;
  critical) FAIL_ARGS=(--fail-on critical) ;;
  never) ;;
  *)
    echo "::error::'fail-on' is '${FAIL_ON}', but it can only be never, high or critical."
    exit 1 ;;
esac

# The baseline can be the report of an earlier step, in the folder that is emptied below
if [ -n "$BASELINE" ]; then
  if [ "$FAIL_ON" = never ]; then
    echo "::error::'baseline' has no effect without 'fail-on'."
    exit 1
  fi
  if [ ! -f "$BASELINE" ]; then
    echo "::error::There is no baseline '${BASELINE}'."
    exit 1
  fi
  BASELINE_COPY="$(mktemp)"
  trap 'rm -f "$BASELINE_COPY"' EXIT
  cp "$BASELINE" "$BASELINE_COPY"
  FAIL_ARGS+=(--baseline "$BASELINE_COPY")
fi

# Run the scan. Reports of an earlier step would look like the result of this one
mkdir -p "$OUTPUT_DIR"
rm -f "$OUTPUT_DIR"/apeguard-report.* "$OUTPUT_DIR"/*-report.md

# Determine report filename
case "$FORMAT" in
  md) REPORT_FILE="${OUTPUT_DIR}/technical-report.md" ;;
  *)  REPORT_FILE="${OUTPUT_DIR}/apeguard-report.${FORMAT}" ;;
esac

# The outputs are read from the JSON report, so always write that one too
FORMATS="$FORMAT"
[ "$FORMAT" = json ] || FORMATS="${FORMAT},json"

# Execute scan
# Note: --quiet suppresses CLI spinner/debug output, keeping action logs clean
set +e
"$APEGUARD" scan \
  --layers "$LAYER_FLAGS" \
  --format "$FORMATS" \
  --output-dir "$OUTPUT_DIR" \
  --quiet \
  ${FAIL_ARGS[@]+"${FAIL_ARGS[@]}"} \
  "$SCAN_PATH"

SCAN_EXIT=$?
set -e

JSON_REPORT="${OUTPUT_DIR}/apeguard-report.json"
if [ ! -f "$JSON_REPORT" ]; then
  echo "::error::ApeGuard wrote no report (exit code ${SCAN_EXIT})."
  exit 1
fi

# The reports become a workflow artifact, which others can download. ApeGuard
# 1.0.0 and older write secrets to the findings log, and the start of each one to
# the reports. GitHub also rejects their SARIF.
rm -f "${OUTPUT_DIR}/found_findings.jsonl"
python3 "$(dirname "$0")/clean_reports.py" "$OUTPUT_DIR"

# Extract structured outputs from the JSON report
OVERALL_SCORE=$(python3 -c "import json,sys; print((json.load(open(sys.argv[1])).get('scorecard') or {}).get('overall_score', 'not scored'))" "$JSON_REPORT")
# ApeGuard 1.0.0 and older give a layer that didn't run full marks
[ -z "$UNCHECKED" ] || OVERALL_SCORE="not scored"
FINDINGS_COUNT=$(python3 -c "import json,sys; print(len(json.load(open(sys.argv[1]))['findings']))" "$JSON_REPORT")
{
  echo "overall_score=${OVERALL_SCORE}"
  echo "findings_count=${FINDINGS_COUNT}"
  echo "report_path=${REPORT_FILE}"
} >> "$GITHUB_OUTPUT"

# Summary for action log
echo ""
echo "═══════════════════════════════════"
echo "  ApeGuard Scan Complete"
echo "  Overall UZTF Score: ${OVERALL_SCORE}"
echo "  Findings: ${FINDINGS_COUNT}"
echo "  Report: ${REPORT_FILE}"
echo "═══════════════════════════════════"
echo "::endgroup::"

# Report first, then fail: the exit code is 1 for findings at or above
# 'fail-on', and 2 when a requested check didn't run.
if [ "$SCAN_EXIT" -eq 0 ] && [ "$FAIL_ON" != never ] && [ -n "$UNCHECKED" ]; then
  SCAN_EXIT=2
fi
case "$SCAN_EXIT" in
  0) ;;
  1) [ "$FAIL_ON" = never ] || echo "::error::ApeGuard found issues at or above '${FAIL_ON}' severity." ;;
  2) echo "::error::Some requested checks didn't run, so the scan is incomplete." ;;
  *) echo "::error::ApeGuard failed with exit code ${SCAN_EXIT}." ;;
esac
exit "$SCAN_EXIT"
