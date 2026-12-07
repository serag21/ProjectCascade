"""Downscale the 2x renders from tools/store_art/render.js to upload sizes.

    python tools/store_art/finalize.py <renderDir> [outDir=release/art]

Icon, pass and product images become 512x512 PNG; thumbnails 1920x1080 PNG.
Writes release/art/manifest.json with sizes and SHA-256 so uploads are traceable.
"""
from __future__ import annotations
import hashlib, json, sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]

def main(argv: list[str]) -> int:
    src = Path(argv[0]); out = Path(argv[1]) if len(argv) > 1 else ROOT / "release" / "art"
    out.mkdir(parents=True, exist_ok=True)
    items = json.loads((src / ".render-list.json").read_text())
    manifest = {"generator": "tools/store_art/render.js + finalize.py",
                "provenance": "original renders from design/fable/data part lists; local Inter Display font (SIL OFL); no third-party art",
                "files": []}
    for it in items:
        if it["name"] == "lineup":
            continue
        im = Image.open(it["raw"]).convert("RGB").resize((it["w"], it["h"]), Image.LANCZOS)
        path = out / f"{it['name']}.png"
        im.save(path, optimize=True)
        data = path.read_bytes()
        manifest["files"].append({"name": it["name"], "file": path.name, "size": [it["w"], it["h"]],
                                  "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()})
    lineup = src / "lineup.2x.png"
    if lineup.exists():
        Image.open(lineup).convert("RGB").resize((1600, 520), Image.LANCZOS).save(out / "review_lineup.png", optimize=True)
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"wrote {len(manifest['files'])} images to {out}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
