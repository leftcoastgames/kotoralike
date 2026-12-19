#!/usr/bin/env python3
"""shell_lint.py — the shell comment-law auditor (AGENTS.md §2, fifth skin).

For every tracked .sh script:
  - line 1 is a shebang
  - a `#` comment appears within the first four lines (the skin's
    header: the script's name and purpose)
  - the script parses (`bash -n`)
Exit 1 on any violation.
"""
import subprocess
import sys
from pathlib import Path


def tracked_scripts():
    out = subprocess.run(["git", "ls-files", "--", "*.sh", "**/*.sh"],
                         capture_output=True, text=True, check=True)
    return sorted(set(line for line in out.stdout.splitlines() if line))


def main():
    scripts = tracked_scripts()
    violations = []
    for script in scripts:
        try:
            lines = Path(script).read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError as error:
            violations.append(f"{script}: unreadable ({error})")
            continue
        first = lines[0] if lines else ""
        if first.startswith("#!"):
            pass  # executable script — shebang present
        elif first.lstrip().startswith("#"):
            pass  # a sourced library (deploy-lib.sh) — no shebang by design
        else:
            violations.append(f"{script}: line 1 must be a shebang or a comment (sourced library)")
        if not any(line.lstrip().startswith("#") and not line.startswith("#!")
                   for line in lines[:4]):
            violations.append(f"{script}: no header comment in the first four lines (§2 shell skin)")
        parse = subprocess.run(["bash", "-n", script], capture_output=True, text=True)
        if parse.returncode != 0:
            violations.append(f"{script}: bash -n failed: {parse.stderr.strip()[:120]}")

    if violations:
        for violation in violations:
            print(f"shell_lint: {violation}", file=sys.stderr)
        print(f"shell_lint: {len(violations)} violation(s)", file=sys.stderr)
        return 1
    print(f"shell_lint: clean ({len(scripts)} scripts)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
