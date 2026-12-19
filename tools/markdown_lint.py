#!/usr/bin/env python3
"""markdown_lint.py — the docs-stack gate: naming, links, a11y, structure.

The docs repos' tests and a11y in one pass:
  - the naming law: every non-canonical document is kebab-case .md
  - link integrity: relative links and [[wikilinks]] must resolve
  - a11y: every image carries non-empty alt text
  - structure: headings never skip a level (h1 -> h3 is a violation)
Usage: markdown_lint.py [--skip DIR]...
  --skip DIR   exclude a directory prefix (vendored trees, generated docs)
Exit 1 on any violation. Exit 0 on a clean tree.
"""
import re
import subprocess
import sys
from pathlib import Path

# The memory set's names are fixed by law (AGENTS.md §6 / LAYOUT.md) —
# they predate the kebab rule and never conform to it. The set also
# covers the law files (AGENTS/LAYOUT), the GitHub/template mirrors of
# canonical names, and the attribution template.
CANONICAL = {
    "instructions.md", "dev_log.md", "decisions.md", "current_plan.md",
    "project_map.md", "roadmap.md", "readme.md", "contributing.md",
    "security.md", "license.md", "license-assets.md", "code_of_conduct.md",
    "agents.md", "layout.md", "usage.md", "project-status.md",
    "pull_request_template.md", "attribution-template.md",
    "current_plan-stub.md", "dev_log-stub.md", "decisions-stub.md",
    "instructions-archive.md",
}
KEBAB = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*\.md$")
MD_LINK = re.compile(r"\[[^\]]*\]\(([^)]+)\)")
WIKILINK = re.compile(r"\[\[([^\]|]+)(?:\|[^\]]*)?\]\]")
IMAGE = re.compile(r"!\[([^\]]*)\]\(([^)]+)\)")
HEADING = re.compile(r"^(#{1,6})\s")


def tracked_md():
    out = subprocess.run(["git", "ls-files", "--", "*.md", "**/*.md"],
                         capture_output=True, text=True, check=True)
    return sorted(set(line for line in out.stdout.splitlines() if line))


def main():
    argv = sys.argv[1:]
    skips = []
    i = 0
    while i < len(argv):
        if argv[i] == "--skip":
            skips.append(argv[i + 1].rstrip("/"))
            i += 2
        else:
            i += 1
    all_docs = tracked_md()
    docs = [doc for doc in all_docs
            if not any(doc.startswith(skip + "/") for skip in skips)]
    stems = {}
    for doc in all_docs:
        p = Path(doc)
        stems.setdefault(p.stem.lower(), doc)
        stems.setdefault(p.name.lower(), doc)
    violations = []

    for doc in docs:
        p = Path(doc)
        if p.name.lower() not in CANONICAL and not KEBAB.match(p.name):
            violations.append(f"{doc}: filename off the kebab law")
        if p.is_symlink():
            continue  # law symlinks resolve locally and dangle on CI — never lint their content
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        lines = text.splitlines()
        prev_level = 0
        for number, line in enumerate(lines, 1):
            for target in MD_LINK.findall(line):
                if target.startswith(("http://", "https://", "mailto:", "#")):
                    continue
                target_path = target.split("#", 1)[0].strip()
                if not target_path:
                    continue
                if not (p.parent / target_path).exists():
                    violations.append(f"{doc}:{number}: broken link -> {target}")
            for link in WIKILINK.findall(line):
                stem = link.strip().lower()
                if stem not in stems:
                    violations.append(f"{doc}:{number}: unresolved wikilink -> {link}")
            for alt, _src in IMAGE.findall(line):
                if not alt.strip():
                    violations.append(f"{doc}:{number}: image without alt text (a11y)")
            heading = HEADING.match(line)
            if heading:
                level = len(heading.group(1))
                if prev_level and level > prev_level + 1:
                    violations.append(
                        f"{doc}:{number}: heading skips a level (h{prev_level} -> h{level})")
                prev_level = level

    if violations:
        for violation in violations:
            print(f"markdown_lint: {violation}", file=sys.stderr)
        print(f"markdown_lint: {len(violations)} violation(s)", file=sys.stderr)
        return 1
    print(f"markdown_lint: clean ({len(docs)} documents)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
