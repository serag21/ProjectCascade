"""Generate game/ReplicatedStorage/Spark/Design/CreatureArt.luau from the Claude Design spec.

Source: design/sparkart/creature_spec.json (12 species x 7 rarities, merged showroom
revision; see docs/design/CLAUDE_DESIGN_HANDOFF.md). The game builds creatures in the
spec's PRIMITIVE mode (handoff performance guidance: the detailed wedge/tube
assemblies reach 90 parts and wait for real meshes and mobile benchmarks), so this
script bakes exactly what design/sparkart/builder/SparkArt/SparkBuilder.luau does with
{geometry="primitive", details=false, outline=false} into plain data:

  * every primitive part record with its final rotation (right and up vectors), so the
    game's builder only instantiates; plate records get their polygon-centre offset
  * the two eyes computed from the face record (SparkBuilder's rules, normal size)
  * the merged Studio fixes: wings moved in (x0.77, -0.17), Pip Pop's scarf enlarged,
    ForceField drawn as thin translucent SmoothPlastic, gold armour as Metal
  * detail-only accents (asDecal, countsAsPart=false, Decal records) are dropped
  * the animated rarity effects (Aura, Halo beads, Wings, Orbs) are NOT parts here:
    RarityFx owns them (LOD, lite pens, reduced motion). Their design dimensions go to
    `fx` so RarityFx draws them at the reviewed size and place
  * the spec's static hover lift is removed (CreatureView lifts by the Hover attribute)

Units are design studs at size "normal"; CreatureKit applies ART_SCALE and the size
trait. Deterministic: two runs give identical bytes.

Usage:
  python tools/gen_spark_art.py           # write the module
  python tools/gen_spark_art.py --check   # fail if the committed module is stale
Stdlib only. Offline.
"""
from __future__ import annotations

import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "design" / "sparkart" / "creature_spec.json"
OUT = ROOT / "game" / "ReplicatedStorage" / "Spark" / "Design" / "CreatureArt.luau"
RARITIES = ["common", "uncommon", "rare", "epic", "legendary", "mythic", "secret"]
FX_NAME = re.compile(r"^(Aura|Halo\d+|Wing[LR]|Orb\d+)$")
MATERIALS = {"SmoothPlastic", "Neon", "Glass", "Metal"}


# ------------------------------------------------------------------ vector math
def add(a, b): return [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
def sub(a, b): return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
def mul(a, k): return [a[0] * k, a[1] * k, a[2] * k]
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
def mag(a): return math.sqrt(dot(a, a))
def unit(a): return mul(a, 1 / mag(a))


def basis(x, y):
    """SparkBuilder.basis: X axis = x, Y axis as close to y as possible. Returns (X, Y)."""
    x = unit(x)
    yy = sub(y, mul(x, dot(y, x)))
    if mag(yy) < 1e-4:
        yy = [0, 1, 0] if abs(x[1]) < 0.9 else [1, 0, 0]
        yy = sub(yy, mul(x, dot(yy, x)))
    return x, unit(yy)


def perpendicular(a):
    t = [0, 1, 0] if abs(a[1]) < 0.9 else [1, 0, 0]
    return unit(sub(t, mul(a, dot(t, a))))


def rot_xyz(rx, ry, rz):
    """CFrame.Angles(rx, ry, rz) = Rx * Ry * Rz; returns (X, Y) columns."""
    cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
    rxm = [[1, 0, 0], [0, cx, -sx], [0, sx, cx]]
    rym = [[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]
    rzm = [[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]

    def mm(a, b):
        return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
    m = mm(mm(rxm, rym), rzm)
    return [m[0][0], m[1][0], m[2][0]], [m[0][1], m[1][1], m[2][1]]


def compose(xy, angle_y):
    """basis * CFrame.Angles(0, angle_y, 0): rotate the frame about its own Y axis."""
    X, Y = xy
    Z = cross(X, Y)
    c, s = math.cos(angle_y), math.sin(angle_y)
    # columns of R * Ry: X' = X*c - Z*s, Y' = Y
    return sub(mul(X, c), mul(Z, s)), Y


# ------------------------------------------------------------------ records
def part_record(rec: dict, lift: float) -> dict:
    """One primitive part in SparkBuilder's primitive mode, minus the hover lift."""
    pos = list(rec["position"])
    size = list(rec["size"])
    shape = rec["shape"]
    rot = None
    tube = False
    if rec["name"] == "Scarf":
        size = [size[0] * 2.1, size[1] * 1.13, size[2] * 1.16]
    if shape == "Ball":
        pass
    elif shape == "Cylinder" and rec.get("axisLocal"):
        rot = basis(rec["axisLocal"], perpendicular(unit(rec["axisLocal"])))
        tube = True
    elif shape == "Cylinder":
        u, v = rec["axesLocal"]["u"], rec["axesLocal"]["v"]
        rot = basis(cross(u, v), u)
    elif shape == "Block" and rec.get("axesLocal"):
        u, v = rec["axesLocal"]["u"], rec["axesLocal"]["v"]
        xs = [p[0] for p in rec["polygon2D"]]
        ys = [p[1] for p in rec["polygon2D"]]
        pos = add(pos, add(mul(u, (min(xs) + max(xs)) / 2), mul(v, (min(ys) + max(ys)) / 2)))
        rot = basis(u, v)
    elif shape == "Block" and rec.get("axisLocal"):
        ax = rec["axisLocal"]
        rot = compose(basis(perpendicular(unit(ax)), ax), math.radians(45))
    elif rec.get("rotationDeg"):
        r = rec["rotationDeg"]
        rot = rot_xyz(math.radians(r[0]), math.radians(r[1]), math.radians(r[2]))
    material = rec.get("material") or "SmoothPlastic"
    if rec.get("materialUpgrade") == "Metal":
        material = "Metal"
    transparency = rec.get("transparency") or 0
    if material == "ForceField":
        material = "SmoothPlastic"  # ForceField needs mesh UVs; thin translucent plastic reads
    assert material in MATERIALS, (rec["name"], material)
    pos[1] -= lift
    out = {"n": rec["name"], "g": "b" if rec["group"] == "base" else "e", "c": rec["color"].upper(),
           "s": shape, "z": size, "p": pos}
    if material != "SmoothPlastic":
        out["m"] = material
    if transparency:
        out["t"] = transparency
    if rot:
        out["x"], out["y"] = rot
    if tube:
        out["tube"] = True
    return out


def eyes(r: dict, parts: list, lift: float) -> tuple[dict, list]:
    """SparkBuilder's eye rule at size normal (CreatureKit scales eye size by the size rule)."""
    face = r["face"]
    hc, hr = face["headCentre"], face["headRadii"]
    flat_front = None
    for p in parts:  # Block head/body: eyes sit on its flat front face
        if p["s"] == "Block" and p["g"] == "b" and p["n"] in ("Head", "Body", "Torso"):
            if p["n"] == "Head" or flat_front is None:
                flat_front = p["p"][2] - p["z"][2] * 0.5
    ed = min(hr[0], hr[1]) * 0.66
    size = [ed * 0.85, ed, ed * 0.55]
    z = flat_front - size[2] * 0.08 if flat_front is not None else hc[2] - hr[2] * 0.88
    out = []
    for side in (-1, 1):
        out.append([hc[0] + side * hr[0] * 0.42, hc[1] + hr[1] * 0.04 - lift, z])
    return {"d": size, "c": face["pupilColor"].upper()}, out


def fx_record(r: dict, lift: float) -> dict:
    """Design dimensions for RarityFx (normal size, design studs, ground-relative)."""
    by = {p["name"]: p for p in r["parts"]}
    fx = {}
    if "Aura" in by:
        fx["aura"] = by["Aura"]["size"][1]
    halo = [p for n, p in by.items() if re.match(r"^Halo\d+$", n)]
    if halo:
        centre = r["attachments"].get("HaloCentre") or [0, 0, 0]
        radius = sum(math.hypot(p["position"][0] - centre[0], p["position"][2] - centre[2]) for p in halo) / len(halo)
        fx["halo"] = {"n": len(halo), "y": sum(p["position"][1] for p in halo) / len(halo) - lift,
                      "r": radius, "d": halo[0]["size"][0]}
    if "WingL" in by:
        w = by["WingL"]
        pos = w["position"]
        fx["wing"] = {"x": abs(pos[0]) * 0.77, "y": pos[1] - 0.17 - lift, "z": pos[2],
                      "w": w["size"][1], "h": w["size"][2], "t": w.get("transparency") or 0.4}
    orbs = [p for n, p in by.items() if re.match(r"^Orb\d+$", n)]
    if orbs:
        fx["orb"] = {"n": len(orbs), "y": sum(p["position"][1] for p in orbs) / len(orbs) - lift,
                     "r": sum(math.hypot(p["position"][0], p["position"][2]) for p in orbs) / len(orbs),
                     "d": orbs[0]["size"][0]}
    return fx


def species_record(sid: str, sp: dict) -> dict:
    out = {"name": sp["name"], "rarities": {}}
    base_body_y = None
    for rid in RARITIES:
        r = sp["rarities"][rid]
        lift = r.get("hoverStuds") or 0
        parts = []
        for rec in r["parts"]:
            if rec.get("kind") == "Decal" or rec.get("asDecal") or rec.get("countsAsPart") is False:
                continue  # detail-only accents (BillboardGui marks / composite plates)
            if FX_NAME.match(rec["name"]):
                continue  # RarityFx draws these (see fx)
            # Spec positions include the static hover lift, except the ground aura.
            parts.append(part_record(rec, lift))
        eye, eye_pos = eyes(r, parts, lift)
        body = next((p for p in parts if p["g"] == "b" and p["n"] in ("Body", "Torso")), parts[0])
        if base_body_y is None:
            base_body_y = body["p"][1]
        # The lift really was static: the body is back where the Common's is.
        assert abs(body["p"][1] - base_body_y) < 0.35, (sid, rid, body["p"][1], base_body_y)
        out["rarities"][rid] = {"parts": parts, "eye": eye, "eyes": eye_pos, "fx": fx_record(r, lift),
                                "hover": lift, "secret": rid == "secret"}
    return out


# ------------------------------------------------------------------ Luau output
def num(v) -> str:
    v = round(float(v), 4)
    if v == 0:
        return "0"
    if v == int(v):
        return str(int(v))
    return repr(v)


def lua(value, indent: int = 0) -> str:
    pad = "\t" * indent
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return num(value)
    if isinstance(value, str):
        return json.dumps(value)
    if isinstance(value, list):
        if all(isinstance(v, (int, float)) for v in value):
            return "{" + ", ".join(num(v) for v in value) + "}"
        inner = ",\n".join(pad + "\t" + lua(v, indent + 1) for v in value)
        return "{\n" + inner + ",\n" + pad + "}"
    if isinstance(value, dict):
        compact = all(not isinstance(v, (dict, list)) or (isinstance(v, list) and all(isinstance(x, (int, float)) for x in v))
                      for v in value.values())
        items = [f"{k} = {lua(v, indent + 1)}" if re.match(r"^[A-Za-z_]\w*$", k) else f"[{json.dumps(k)}] = {lua(v, indent + 1)}"
                 for k, v in value.items()]
        if compact:
            return "{" + ", ".join(items) + "}"
        return "{\n" + ",\n".join(pad + "\t" + i for i in items) + ",\n" + pad + "}"
    raise TypeError(type(value))


def render() -> str:
    spec = json.loads(SPEC.read_text(encoding="utf-8"))
    species = {sid: species_record(sid, sp) for sid, sp in spec["species"].items()}
    data = {"budgets": {"base": spec["budgets"]["basePartsMax"], "effects": spec["budgets"]["effectPartsMax"]},
            "rarities": RARITIES, "species": species}
    header = ("-- GENERATED by tools/gen_spark_art.py from design/sparkart/creature_spec.json. Do not edit.\n"
              "-- Primitive-mode creature art (Claude Design, merged showroom revision): parts with final\n"
              "-- rotations (x = right, y = up vectors), eyes, and RarityFx dimensions. Design studs at\n"
              "-- size normal, ground at y = 0, hover lift removed. See docs/design/CLAUDE_DESIGN_HANDOFF.md.\n")
    return header + "return " + lua(data) + "\n"


def main() -> int:
    text = render()
    if "--check" in sys.argv:
        current = OUT.read_text(encoding="utf-8") if OUT.exists() else ""
        if current != text:
            print(f"stale: {OUT.relative_to(ROOT)} (run python tools/gen_spark_art.py)")
            return 1
        print("CreatureArt.luau is up to date")
        return 0
    OUT.write_text(text, encoding="utf-8", newline="\n")
    print(f"wrote {OUT.relative_to(ROOT)} ({len(text):,} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
