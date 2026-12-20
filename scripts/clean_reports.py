"""Repair the reports of ApeGuard 1.0.0 and older before they are uploaded."""

import json
import pathlib
import re
import sys

# The advice for a Gitleaks finding ends with the start of the secret:
# git log --all -p -S "<first 20 characters>"`
# Match up to the backtick that closes the command, at the end of the field or line.
QUOTED = re.compile(r"git log --all -p -S .{0,200}?`(?=\"|<|\s|$)")


def without_null(value):
    """GitHub rejects a SARIF report with null in it."""
    if isinstance(value, dict):
        return {k: without_null(v) for k, v in value.items() if v is not None}
    if isinstance(value, list):
        return [without_null(item) for item in value if item is not None]
    return value


for report in pathlib.Path(sys.argv[1]).iterdir():
    if report.suffix not in {".md", ".json", ".html", ".sarif"}:
        continue
    text = QUOTED.sub("git log`", report.read_text(encoding="utf-8"))
    if report.suffix == ".sarif":
        text = json.dumps(without_null(json.loads(text)), indent=2)
    report.write_text(text, encoding="utf-8")
