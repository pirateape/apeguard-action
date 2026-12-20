"""Remove the quoted start of each secret from the reports of ApeGuard 1.0.0 and older.

Its advice for a Gitleaks finding ends with: git log --all -p -S "<first 20 characters>"
"""

import pathlib
import re
import sys

# Up to the backtick that closes the command, at the end of the field or line
QUOTED = re.compile(r"git log --all -p -S .{0,200}?`(?=\"|<|\s|$)")

for report in pathlib.Path(sys.argv[1]).iterdir():
    if report.suffix in {".md", ".json", ".html", ".sarif"}:
        text = report.read_text(encoding="utf-8")
        report.write_text(QUOTED.sub("git log`", text), encoding="utf-8")
