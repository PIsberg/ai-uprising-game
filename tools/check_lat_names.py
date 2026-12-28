"""Keep the section names in CLAUDE.md alive.

CLAUDE.md lists the traps that reach across systems and names, in brackets, the
lat.md section that explains each: "[Time Slip]". `lat check` reads only lat.md/
and the code, so a section that is renamed or removed there would leave a dead
name here with nothing to notice it (#616).

Fails (exit 1) on a bracketed name in CLAUDE.md's trap list that is the heading
of no section, and on a [[file#Section]] link in CLAUDE.md or README.md whose file
or section is missing.

  python tools/check_lat_names.py
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TRAPS = "## Traps that reach across systems"


def headings() -> dict[str, set[str]]:
    out = {}
    for f in sorted((ROOT / "lat.md").glob("*.md")):
        text = f.read_text(encoding="utf-8")
        out[f.stem] = {m.strip() for m in re.findall(r"^#{2,} (.+)$", text, re.M)}
    return out


def main() -> int:
    heads = headings()
    every = set().union(*heads.values())
    claude = (ROOT / "CLAUDE.md").read_text(encoding="utf-8")
    if TRAPS not in claude:
        print(f"CLAUDE.md has no '{TRAPS}'")
        return 1
    traps = re.split(r"^## ", claude.split(TRAPS, 1)[1], maxsplit=1, flags=re.M)[0]
    names = [n for group in re.findall(r"(?<!\[)\[([^\[\]]+)\](?![\](])", traps) for n in group.split(", ")]
    bad = [f"CLAUDE.md: [{n}] is the heading of no lat.md section" for n in names if n not in every]
    links = 0
    for doc in ("CLAUDE.md", "README.md"):
        for file, path in re.findall(r"\[\[([\w./-]+)#([^\]|]+)", (ROOT / doc).read_text(encoding="utf-8")):
            links += 1
            file = file.removeprefix("lat.md/")
            if file not in heads or path.split("#")[-1].strip() not in heads[file]:
                bad.append(f"{doc}: [[{file}#{path}]] leads nowhere")
    if not names:
        bad.append("CLAUDE.md: the trap list names no section at all")
    if bad:
        print("section names check FAILED:")
        for b in bad:
            print("  - " + b)
        return 1
    print(f"section names OK: {len(names)} names and {links} links into {len(every)} sections")
    return 0


if __name__ == "__main__":
    sys.exit(main())
