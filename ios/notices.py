#!/usr/bin/env python3
"""Print the licenses of everything built into lueur, for its downloads."""
import json, pathlib, subprocess, sys

root = pathlib.Path(__file__).resolve().parent.parent
meta = json.loads(subprocess.check_output(
    ["cargo", "metadata", "--format-version", "1", "--filter-platform", sys.argv[1]], cwd=root / "core"))
used = {n["id"] for n in meta["resolve"]["nodes"]}
texts, bare = {}, []
for p in sorted(meta["packages"], key=lambda p: p["name"]):
    if p["id"] not in used or p["source"] is None:
        continue  # lueur and Anki themselves are under LICENSE
    name = f'{p["name"]} {p["version"]}'
    folder = pathlib.Path(p["manifest_path"]).parent
    files = [f for f in sorted(folder.iterdir())
             if f.is_file() and f.name.upper().startswith(("LICENSE", "LICENCE", "COPYING", "COPYRIGHT", "NOTICE", "UNLICENSE"))]
    for f in files:
        texts.setdefault(f.read_text(errors="replace").strip(), []).append(name)
    if not files:
        bare.append(f'{name}: {p["license"]}, by {", ".join(p["authors"]) or "its authors"}, {p["repository"] or ""}')
print("lueur is under the GNU AGPL, in LICENSE.txt. It includes these works, under their own licenses.\n")
print("=" * 72 + "\nMathJax 3.2.2\n\n" + (root / "docs/mathjax/LICENSE").read_text().strip() + "\n")
for text, names in texts.items():
    print("=" * 72 + "\n" + ", ".join(sorted(set(names))) + "\n\n" + text + "\n")
print("=" * 72 + "\nThese don't come with a license file:\n\n" + "\n".join(bare))
