# 🔒 ApeGuard GitHub Action

[![CI](https://github.com/pirateape/apeguard-action/actions/workflows/ci.yml/badge.svg)](https://github.com/pirateape/apeguard-action/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**Layered security scanning in CI/CD** — Betterleaks (secrets), Semgrep (SAST), Trivy (SCA + container), and Nuclei (DAST). Every finding is mapped to the [Unified Zero Trust Framework (UZTF)](https://github.com/pirateape/unified-zero-trust-framework) with quantitative scoring.

```yaml
- uses: pirateape/apeguard-action@v1
  with:
    scan-path: .
    layers: secrets,sast,sca
    format: sarif
    upload-sarif: true
```

## Features

- **5 scanner layers** — secrets scanning, static analysis, dependency audit, container scan, web DAST
- **Zero Trust scorecard** — every finding maps to the 12 UZTF pillars (0–1200 score)
- **SARIF upload** — results appear in GitHub Security tab
- **Audience reports** — technical, executive, and roadmap formats
- **Minimal setup** — no configuration files needed for basic usage

## Usage

### Quick start — CI gate

```yaml
name: Security Scan
on: [push, pull_request]

jobs:
  security-scan:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      security-events: write  # for SARIF upload
    steps:
      - uses: actions/checkout@v4
      - uses: pirateape/apeguard-action@v1
        with:
          scan-path: .
          format: sarif
          upload-sarif: true
```

### Full configuration

```yaml
- uses: pirateape/apeguard-action@v1
  with:
    # Directory or repository to scan (default: '.')
    scan-path: ./src

    # Scanner layers to enable (default: 'secrets,sast,sca')
    #   secrets    — Betterleaks (hardcoded secrets, credentials)
    #   sast       — Semgrep (code vulnerabilities, injections)
    #   sca        — Trivy (dependency vulnerabilities, CVEs)
    #   container  — Trivy container (Docker image vulnerabilities)
    #   dast       — Nuclei (web application DAST)
    layers: secrets,sast,sca,container

    # Report format (default: 'sarif')
    #   md     — Markdown report (tech + executive + roadmap)
    #   json   — Structured JSON with scorecard and findings
    #   sarif  — SARIF 2.1 for GitHub Security tab integration
    #   html   — Standalone HTML report with visual scorecard
    format: sarif

    # Upload SARIF to GitHub Security tab (default: 'true')
    upload-sarif: true

    # ApeGuard version (default: 'latest')
    version: 0.1.0

    # Fail workflow on findings (default: 'never')
    #   never    — always pass, report results
    #   high     — fail on high or critical findings
    #   critical — fail only on critical findings
    fail-on: high

    # Only fail on findings that this report doesn't have (default: none).
    # See "Fail only on new findings"
    baseline: baseline/apeguard-report.json
```

### Fail only on new findings

Scan the main branch first, and use its report as the baseline for the pull request. This needs ApeGuard 2.3.0 or later.

```yaml
on: pull_request

jobs:
  new-findings:
    runs-on: ubuntu-latest
    permissions:
      contents: read
    steps:
      - uses: actions/checkout@v4
        with:
          ref: ${{ github.event.pull_request.base.sha }}
          path: before
      - uses: actions/checkout@v4
        with:
          path: after

      - uses: pirateape/apeguard-action@v1
        with:
          scan-path: before
          layers: secrets
          format: json
          artifact-name: apeguard-before

      - uses: pirateape/apeguard-action@v1
        with:
          scan-path: after
          layers: secrets # the same as above
          format: json
          fail-on: high
          baseline: ${{ runner.temp }}/apeguard-reports/apeguard-report.json
```

The reports still have all findings. Don't take the baseline from the pull request itself: then it could hide its own findings.

### Fail-on example

```yaml
- uses: pirateape/apeguard-action@v1
  with:
    layers: secrets,sast,sca
    format: md
    fail-on: high
```

## When a layer can't run

| Layer | Needs | Installed by this action |
|-------|-------|--------------------------|
| `secrets` | Betterleaks, or Gitleaks for ApeGuard 2.2.0 and older | Yes, a fixed version with a verified checksum. The action fails if it can't be installed |
| `sast` | Semgrep | No |
| `sca`, `container` | Trivy | No |
| `dast` | Nuclei | No |

Install the other tools in an earlier step. A layer without its tool isn't checked: the action shows a warning and gives no score, and it fails when `fail-on` is set. A value of `fail-on` that doesn't exist is an error.

Reports never contain the secrets that were found, only their kind, file and line.

## Outputs

| Output | Description |
|--------|-------------|
| `overall-score` | Overall UZTF score, or `not scored` when a requested layer didn't run |
| `findings-count` | Total number of findings |
| `report-path` | Path to generated report file |

## Example workflow — deploy gate

```yaml
name: Security Gate
on:
  pull_request:
    branches: [main]

jobs:
  security-gate:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      security-events: write
    steps:
      - uses: actions/checkout@v4
      - uses: pirateape/apeguard-action@v1
        id: scan
        with:
          layers: secrets,sast,sca,container
          format: sarif
          upload-sarif: true
          fail-on: high

      - name: Gate check
        if: failure()
        run: |
          echo "❌ Security gate failed — score: ${{ steps.scan.outputs.overall-score }}/1200"
          echo "   Findings: ${{ steps.scan.outputs.findings-count }}"
          exit 1
```

## About

**ApeGuard** is an open-source security scanning CLI written in Rust. This action wraps it for seamless CI/CD integration.

- [ApeGuard CLI](https://github.com/pirateape/ape-guard) — the scanner engine
- [Unified Zero Trust Framework](https://github.com/pirateape/unified-zero-trust-framework) — the scoring model
- [Azure-Security](https://github.com/pirateape/Azure-Security) — Azure defense-in-depth library (complementary)

## License

MIT, see [LICENSE](./LICENSE). The ApeGuard scanner that this action installs has its own license, the [Elastic License 2.0](https://github.com/pirateape/ape-guard/blob/main/LICENSE).
