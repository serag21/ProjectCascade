"""Roblox Open Cloud release setup for Lasso a Spark (Project Cascade [DEV]).

Every write is a PLAN unless --apply is given, and nothing here can make the game
public or put anything on sale except `go-live`, which needs --owner-approved.

    python tools/roblox_cloud.py status                    # read-only: universe, passes, products
    python tools/roblox_cloud.py monetization [--apply]    # create the 4 passes + 4 products, NOT for sale
    python tools/roblox_cloud.py audio [--apply] [--limit N] [--keys a,b]
    python tools/roblox_cloud.py store [--apply] [--set-name]   # icon, thumbnails, alt text, description
    python tools/roblox_cloud.py go-live --owner-approved [--apply]  # put items on sale + write MonetizationIds

Add --via-studio STUDIO_ID to any command to send the requests through Roblox Studio's
MCP server (open_cloud_invoke, signed with the creator's Assistant permissions) instead
of an API key. Scopes are then granted in Studio: Assistant > Settings > MCP Permissions.

API key: env ROBLOX_API_KEY (sent as x-api-key). In a cloud session whose proxy
injects the key, set ROBLOX_API_KEY=proxy-injected. Scopes needed on the key (Creator
Hub > Open Cloud > API Keys, restricted to this experience):
    universe:write is NOT needed. Needed: game-pass:read, game-pass:write,
    developer-product:read, developer-product:write, asset:read, asset:write,
    legacy-universe:manage (icon/thumbnails), universe.place:write (description).

Idempotent: created IDs are kept in release/cloud_ledger.json (no secrets) and
existing items are matched by name before anything is created. Audio uploads are
budgeted (Roblox: 10 per month without ID verification, 100 with it), so `audio`
uploads in priority order and stops at --limit.
Self-test: python tests/test_roblox_cloud.py
"""
from __future__ import annotations

import argparse
import json
import mimetypes
import os
import re
import shutil
import ssl
import sys
import time
import urllib.error
import urllib.request
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import set_audio_ids  # noqa: E402
import set_monetization_ids  # noqa: E402

API = "https://apis.roblox.com"
UNIVERSE = 10769277416
PLACE = 127090454461830
LEDGER = ROOT / "release" / "cloud_ledger.json"
ART = ROOT / "release" / "art"
AUDIO = ROOT / "assets" / "audio"
CATALOG = ROOT / "game" / "ReplicatedStorage" / "Spark" / "AudioCatalog.luau"
SHOP = ROOT / "game" / "ReplicatedStorage" / "Spark" / "Shop.luau"
IDS_JSON = ROOT / "build" / "monetization-ids.json"
# --via-studio uploads only from folders the creator approved in Studio (Assistant Settings >
# MCP Permissions), so every file is staged into this one fixed folder first.
STUDIO_UPLOAD_DIR = Path(os.environ.get("STUDIO_UPLOAD_DIR") or Path.home() / "ProjectCascadeUploads")

# Exact store text. Each line states what the item does (no odds, no pressure).
PASS_TEXT = {
    "double": "Every Spark in your pen earns double cash, forever.",
    "vip": "+6 pen slots, +25% cash, a VIP tag and a rainbow lasso. Forever.",
    "mega": "Carry 2 more Sparks per trip, +1 stud snap reach and a golden lasso. Forever.",
    "swift": "Run speed +4 and your dash recharges 0.4 s faster. Forever.",
    "trails": "6 exclusive trails, yours forever: Neon Pulse, Sunfire, Frostbite, Jelly Jet, Storm Cell and Candy Rainbow. Looks only.",
}
PRODUCT_TEXT = {
    "cash_s": "Instant cash: 10 minutes of your pen's income (at least $5,000).",
    "cash_m": "Instant cash: 35 minutes of your pen's income (at least $20,000).",
    "cash_l": "Instant cash: 100 minutes of your pen's income (at least $60,000).",
    "skip_zone": "Unlocks your next zone right away. If every zone is open, you get 100 minutes of income (at least $60,000) instead.",
}
# Upload order: biggest player-facing gain first. Music has no built-in fallback
# (silent without an upload); the core loop cues come next.
AUDIO_PRIORITY = [
    "music_meadow", "catch", "bank", "pop", "chain_tier", "start_whistle", "dash", "golden_catch",
    "ui_click", "countdown", "signature", "gate_open", "golden_spawn", "stampede_rumble", "buzzer",
    "round_reward", "upgrade", "rank_up", "ui_claim", "zap", "loop_close", "loop_cinch", "loop_whiff",
    "ribbon_tick", "music_meadow_finale", "music_canyon", "music_aurora", "music_canyon_finale",
    "music_aurora_finale", "voice_pip", "voice_bunvolt", "voice_cubloom", "voice_flutter", "starstruck",
]
THUMBNAILS = [
    ("thumb_1_lasso.png", "A player runs a glowing ribbon around a herd of cute Sparks in a bright meadow."),
    ("thumb_2_pen.png", "A fenced pen full of Sparks with rarity tags and a big cash counter."),
    ("thumb_3_storm.png", "A purple Mega Storm sky with lightning and a Mythic rainbow Spark."),
    ("thumb_4_zones.png", "Three zones side by side: Pop Meadow, Fizz Canyon and Aurora Arcade."),
    ("thumb_5_legends.png", "Four glowing Sparks from Epic to Secret, with light halos, wings and orbiting motes."),
]
STORE_NAME = "Lasso a Spark ⚡"
STORE_DESCRIPTION = (ROOT / "release" / "store_description.txt")


class CloudError(Exception):
    pass


# ---------------------------------------------------------------- catalog
def shop_catalog(text: str | None = None) -> dict:
    """Parse names and list prices from Shop.luau so the store never drifts from the game."""
    text = text if text is not None else SHOP.read_text(encoding="utf-8")
    out = {"passes": {}, "products": {}}
    for section, header in (("passes", "Shop.PASSES"), ("products", "Shop.PRODUCTS")):
        start = text.index(header + " = {")
        end = text.index("\n}", start)
        for m in re.finditer(r'\{key = "(\w+)", name = "([^"]+)", price = (\d+)', text[start:end]):
            out[section][m.group(1)] = {"name": m.group(2), "price": int(m.group(3))}
    if list(out["passes"]) != set_monetization_ids.PASSES or list(out["products"]) != set_monetization_ids.PRODUCTS:
        raise CloudError(f"Shop.luau keys {out} do not match set_monetization_ids")
    return out


# ---------------------------------------------------------------- http
class Client:
    def __init__(self, key: str, opener=None, sleep=time.sleep, log=print):
        self.key, self.sleep, self.log = key, sleep, log
        self.opener = opener or self._default_opener()

    @staticmethod
    def _default_opener():
        ctx = ssl.create_default_context(cafile=os.environ.get("SSL_CERT_FILE") or os.environ.get("REQUESTS_CA_BUNDLE") or None)
        return urllib.request.build_opener(urllib.request.HTTPSHandler(context=ctx))

    def request(self, method: str, path: str, body: bytes | None = None, ctype: str | None = None):
        headers = {"x-api-key": self.key, "User-Agent": "spark-release-tool"}
        if ctype:
            headers["Content-Type"] = ctype
        req = urllib.request.Request(API + path, data=body, method=method, headers=headers)
        for attempt in range(4):
            try:
                with self.opener.open(req, timeout=60) as resp:
                    raw = resp.read()
                    return json.loads(raw) if raw else {}
            except urllib.error.HTTPError as err:
                detail = err.read().decode("utf-8", "replace")[:400]
                if err.code in (429, 500, 502, 503) and attempt < 3:
                    self.sleep(2 ** attempt)
                    continue
                raise CloudError(f"{method} {path} -> HTTP {err.code}: {detail}") from None
        raise CloudError(f"{method} {path}: retries exhausted")

    def get(self, path):
        return self.request("GET", path)

    def json(self, method, path, payload):
        return self.request(method, path, json.dumps(payload).encode(), "application/json")

    def form(self, method, path, fields: dict, files: dict | None = None):
        body, ctype = multipart(fields, files or {})
        return self.request(method, path, body, ctype)


def scopes_for(method: str, path: str) -> list:
    """Open Cloud scopes a request needs (passed to Studio so a missing grant names itself)."""
    write = method != "GET"
    if path.startswith("/game-passes/"):
        return ["game-pass:read", "game-pass:write"] if write else ["game-pass:read"]
    if path.startswith("/developer-products/"):
        return ["developer-product:read", "developer-product:write"] if write else ["developer-product:read"]
    if path.startswith("/assets/"):
        return ["asset:read", "asset:write"] if write else ["asset:read"]
    if path.startswith("/legacy-game-internationalization/"):
        return ["legacy-universe:manage"]
    if "/places/" in path:
        return ["universe.place:write"] if write else ["universe.place:read"]
    if path.startswith("/cloud/v2/universes/"):
        return ["universe:write"] if write else ["universe:read"]
    return []


def parse_studio_reply(text: str) -> tuple[int, str]:
    """open_cloud_invoke replies 'METHOD url -> 200 OK' then a blank line and the body."""
    head, _, body = text.partition("\n\n")
    m = re.search(r"-> (\d{3})", head)
    if not m:
        raise CloudError(f"unexpected Studio reply: {text[:300]}")
    return int(m.group(1)), body.strip()


class StudioClient:
    """Same interface as Client, but requests go through Roblox Studio's MCP `open_cloud_invoke`,
    which signs them with the signed-in creator's Assistant permissions (no API key on disk).
    Files must be in a folder approved in Studio: Assistant Settings > MCP Permissions."""

    def __init__(self, studio_id: str, session=None, sleep=time.sleep, log=print):
        self.studio_id, self.sleep, self.log = studio_id, sleep, log
        if session is None:
            import studio_mcp  # noqa: PLC0415 (Windows-only bridge; imported on demand)
            session = studio_mcp.Session(timeout=180)
        self.session = session

    def _invoke(self, method: str, path: str, body=None, encoding=None, files=None):
        args = {"studio_id": self.studio_id, "method": method, "endpoint": path, "scopes": scopes_for(method, path)}
        if body is not None:
            args["body"] = body if isinstance(body, str) else json.dumps(body)
        if encoding:
            args["bodyEncoding"] = encoding
        if files:
            args["files"] = files
        for attempt in range(4):
            text, is_error = self.session.call("open_cloud_invoke", args)
            if is_error and "->" not in text.split("\n", 1)[0]:
                raise CloudError(f"{method} {path} -> Studio refused: {text[:400]}")
            status, raw = parse_studio_reply(text)
            if status in (401, 429, 500, 502, 503) and attempt < 3:
                self.sleep(2 ** attempt)
                continue
            if status >= 400:
                raise CloudError(f"{method} {path} -> HTTP {status}: {raw[:400]}")
            try:
                return json.loads(raw) if raw else {}
            except json.JSONDecodeError:
                return {"raw": raw}
        raise CloudError(f"{method} {path}: retries exhausted")

    def get(self, path):
        return self._invoke("GET", path)

    def json(self, method, path, payload):
        return self._invoke(method, path, payload)

    def stage(self, src: Path) -> Path:
        """Copy an upload into the one folder approved in Studio (stable across checkouts)."""
        STUDIO_UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
        dst = STUDIO_UPLOAD_DIR / src.name
        if not dst.exists() or dst.read_bytes() != src.read_bytes():
            shutil.copyfile(src, dst)
        return dst.resolve()

    def form(self, method, path, fields: dict, files: dict | None = None):
        form = {}
        for name, value in fields.items():
            if value is None:
                continue
            form[name] = ("true" if value else "false") if isinstance(value, bool) else (
                value if isinstance(value, str) else str(value))
        file_list = [{"name": n, "path": str(self.stage(Path(p)))} for n, p in (files or {}).items()]
        if file_list:
            # The Assets API "request" field is passed as an object; Studio JSON-encodes it.
            if "request" in form:
                form["request"] = json.loads(form["request"])
            return self._invoke(method, path, form, None, file_list)
        return self._invoke(method, path, form, "multipart")


def multipart(fields: dict, files: dict) -> tuple[bytes, str]:
    boundary = "----spark" + uuid.uuid4().hex
    parts = []
    for name, value in fields.items():
        if value is None:
            continue
        if isinstance(value, bool):
            value = "true" if value else "false"
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode())
    for name, path in files.items():
        path = Path(path)
        mime = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        if path.suffix.lower() == ".wav":
            mime = "audio/wav"
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"; filename="{path.name}"\r\n'
                     f"Content-Type: {mime}\r\n\r\n".encode() + path.read_bytes() + b"\r\n")
    parts.append(f"--{boundary}--\r\n".encode())
    return b"".join(parts), f"multipart/form-data; boundary={boundary}"


# ---------------------------------------------------------------- ledger
def load_ledger(path: Path = LEDGER) -> dict:
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    return {"universe": UNIVERSE, "passes": {}, "products": {}, "audio": {}, "store": {}}


def save_ledger(ledger: dict, path: Path = LEDGER) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    set_monetization_ids.write_atomic(path, json.dumps(ledger, indent=2, ensure_ascii=False) + "\n")


def _items(resp: dict, *names) -> list:
    for n in names:
        if isinstance(resp.get(n), list):
            return resp[n]
    return []


def _id(item: dict, *names):
    for n in names:
        if item.get(n) not in (None, "", 0):
            return int(item[n])
    return None


def list_passes(c: Client, universe: int) -> list:
    out, token = [], None
    while True:
        q = f"?pageSize=100" + (f"&pageToken={token}" if token else "")
        resp = c.get(f"/game-passes/v1/universes/{universe}/game-passes/creator{q}")
        out += _items(resp, "gamePasses", "data")
        token = resp.get("nextPageToken")
        if not token:
            return out


def list_products(c: Client, universe: int) -> list:
    out, token = [], None
    while True:
        q = f"?pageSize=100" + (f"&pageToken={token}" if token else "")
        resp = c.get(f"/developer-products/v2/universes/{universe}/developer-products/creator{q}")
        out += _items(resp, "developerProducts", "data")
        token = resp.get("nextPageToken")
        if not token:
            return out


# ---------------------------------------------------------------- commands
def cmd_status(c: Client, args, ledger) -> int:
    u = c.get(f"/cloud/v2/universes/{args.universe}")
    print(f"universe {args.universe}: {u.get('displayName')!r} visibility={u.get('visibility')} owner={u.get('user') or u.get('group')}")
    for label, fn in (("passes", list_passes), ("products", list_products)):
        try:
            items = fn(c, args.universe)
            print(f"{label}: {len(items)}")
            for it in items:
                print(f"  {it.get('name')!r} id={_id(it, 'gamePassId', 'productId', 'id')} price={it.get('price') or (it.get('priceInformation') or {}).get('defaultPriceInRobux')} forSale={it.get('isForSale')}")
        except CloudError as e:
            print(f"{label}: unavailable ({e})")
    return 0


def plan_monetization(catalog: dict, existing_passes: list, existing_products: list, ledger: dict) -> list:
    """Return [(section, key, action, id_or_None)] where action is 'keep' or 'create'."""
    names = {"passes": {p.get("name"): _id(p, "gamePassId", "id") for p in existing_passes},
             "products": {p.get("name"): _id(p, "productId", "developerProductId", "id") for p in existing_products}}
    plan = []
    for section in ("passes", "products"):
        for key, item in catalog[section].items():
            known = ledger[section].get(key, {}).get("id") or names[section].get(item["name"])
            plan.append((section, key, "keep" if known else "create", known))
    return plan


def cmd_monetization(c: Client, args, ledger) -> int:
    catalog = shop_catalog()
    plan = plan_monetization(catalog, list_passes(c, args.universe), list_products(c, args.universe), ledger)
    for section, key, action, known in plan:
        item = catalog[section][key]
        image = ART / f"{'pass' if section == 'passes' else 'product'}_{key}.png"
        print(f"{action:6} {section[:-1]:7} {key:9} {item['name']!r} R${item['price']} not-for-sale image={image.name} {known or ''}")
        if action == "keep":
            ledger[section].setdefault(key, {})["id"] = known
            continue
        if not args.apply:
            continue
        fields = {"name": item["name"], "description": (PASS_TEXT if section == "passes" else PRODUCT_TEXT)[key],
                  "price": item["price"], "isForSale": False}
        files = {"imageFile": image} if image.exists() else {}
        if section == "passes":
            resp = c.form("POST", f"/game-passes/v1/universes/{args.universe}/game-passes", fields, files)
            new = _id(resp, "gamePassId", "id")
        else:
            resp = c.form("POST", f"/developer-products/v2/universes/{args.universe}/developer-products", fields, files)
            new = _id(resp, "productId", "developerProductId", "id")
        if not new:
            raise CloudError(f"no id in create response for {key}: {resp}")
        ledger[section][key] = {"id": new, "name": item["name"], "price": item["price"], "forSale": False}
        save_ledger(ledger, args.ledger)
        print(f"  created {key} -> {new} (not for sale)")
    ids = {s: {k: (ledger[s].get(k) or {}).get("id") or 0 for k in catalog[s]} for s in ("passes", "products")}
    if args.apply:
        IDS_JSON.parent.mkdir(parents=True, exist_ok=True)
        IDS_JSON.write_text(json.dumps(ids, indent=2) + "\n", encoding="utf-8")
        save_ledger(ledger, args.ledger)
        print(f"wrote {IDS_JSON} (MonetizationIds.luau is only written by go-live)")
    return 0


def audio_plan(catalog_text: str, ledger: dict, keys: list | None, limit: int) -> list:
    entries = set_audio_ids.parse_catalog(catalog_text)
    order = keys or AUDIO_PRIORITY
    todo, seen_files = [], set()
    for key in order:
        if key not in entries:
            raise CloudError(f"unknown AudioCatalog key {key}")
        fields = entries[key]["fields"]
        file = fields.get("file")
        if fields.get("id") or key in ledger["audio"] or file in seen_files:
            continue
        if any(v.get("file") == file for v in ledger["audio"].values()):
            continue
        seen_files.add(file)
        todo.append((key, file))
    return todo[:limit]


def poll_operation(c: Client, op: dict, tries: int = 30) -> dict:
    path = op.get("path") or ""
    for _ in range(tries):
        if op.get("done"):
            if "error" in op:
                raise CloudError(f"upload failed: {op['error']}")
            return op.get("response") or {}
        c.sleep(2)
        op = c.get(f"/assets/v1/{path}")
    raise CloudError(f"operation {path} not done after {tries} polls")


def cmd_audio(c: Client, args, ledger) -> int:
    text = CATALOG.read_text(encoding="utf-8")
    todo = audio_plan(text, ledger, args.keys.split(",") if args.keys else None, args.limit)
    print(f"{len(todo)} audio upload(s) planned (limit {args.limit}; Roblox allows 10/month unverified, 100 verified)")
    for key, file in todo:
        print(f"  {'upload' if args.apply else 'plan'} {key} <- assets/audio/{file}")
    if not args.apply or not todo:
        return 0
    user = owner_user(c, args.universe)
    mapping = {}
    for key, file in todo:
        request = {"assetType": "Audio", "displayName": f"Spark {key}"[:50],
                   "description": "Original audio for Lasso a Spark (generated by tools/generate_audio.py).",
                   "creationContext": {"creator": {"userId": str(user)}}}
        op = c.form("POST", "/assets/v1/assets", {"request": json.dumps(request)}, {"fileContent": AUDIO / file})
        asset = poll_operation(c, op)
        asset_id = int(asset.get("assetId") or 0)
        state = (asset.get("moderationResult") or {}).get("moderationState")
        if not asset_id:
            raise CloudError(f"no assetId for {key}: {asset}")
        ledger["audio"][key] = {"id": asset_id, "file": file, "moderation": state}
        save_ledger(ledger, args.ledger)
        mapping[key] = asset_id
        print(f"  {key} -> {asset_id} ({state})")
    new_text, changes = set_audio_ids.apply_ids(text, mapping)
    set_monetization_ids.write_atomic(CATALOG, new_text)
    print(f"AudioCatalog.luau: {len(changes)} id field(s) written")
    return 0


def owner_user(c: Client, universe: int) -> int:
    u = c.get(f"/cloud/v2/universes/{universe}")
    owner = u.get("user") or ""
    if not owner.startswith("users/"):
        raise CloudError(f"universe owner is {owner or u.get('group')!r}; group upload is not configured")
    return int(owner.split("/")[1])


def cmd_store(c: Client, args, ledger) -> int:
    lang = args.language
    desc = STORE_DESCRIPTION.read_text(encoding="utf-8").strip()
    print(f"plan: icon release/art/icon.png; {len(THUMBNAILS)} thumbnails + alt text ({lang}); place description ({len(desc)} chars)"
          + (f"; rename to {STORE_NAME!r}" if args.set_name else "; name unchanged"))
    if not args.apply:
        return 0
    base = "/legacy-game-internationalization/v1"
    def source_language_refused(err: CloudError) -> bool:
        # 400 code 26: these localization endpoints refuse the experience's source
        # language; the source-language icon/thumbnails are then a Creator Hub upload.
        return "HTTP 400" in str(err) and ('"code":26' in str(err).replace(" ", "") or "source language" in str(err))
    media_ok = True
    if not ledger["store"].get("icon"):
        try:
            c.form("POST", f"{base}/game-icon/games/{args.universe}/language-codes/{lang}", {}, {"Files": ART / "icon.png"})
            ledger["store"]["icon"] = True
            save_ledger(ledger, args.ledger)
            print("  icon uploaded")
        except CloudError as err:
            if not source_language_refused(err):
                raise
            media_ok = False
            print(f"  icon: Open Cloud refuses the source language ({lang}); upload release/art/icon.png in Creator Hub")
    thumbs = ledger["store"].setdefault("thumbnails", {})
    for file, alt in THUMBNAILS:
        if file in thumbs or not media_ok:
            continue
        try:
            resp = c.form("POST", f"{base}/game-thumbnails/games/{args.universe}/language-codes/{lang}/image", {}, {"Files": ART / file})
        except CloudError as err:
            if not source_language_refused(err):
                raise
            media_ok = False
            print("  thumbnails: refused for the source language; upload release/art/thumb_*.png in Creator Hub")
            continue
        tid = _id(resp, "mediaAssetId", "id", "imageId")
        if tid:
            c.json("POST", f"{base}/game-thumbnails/games/{args.universe}/language-codes/{lang}/alt-text", {"thumbnailId": tid, "altText": alt})
        thumbs[file] = tid
        save_ledger(ledger, args.ledger)
        print(f"  thumbnail {file} -> {tid}")
    order = [thumbs[f] for f, _ in THUMBNAILS if thumbs.get(f)]
    if order:
        c.json("POST", f"{base}/game-thumbnails/games/{args.universe}/language-codes/{lang}/images/order", {"mediaAssetIds": order})
    patch = {"description": desc}
    mask = "description"
    if args.set_name:
        patch["displayName"] = STORE_NAME
        mask += ",displayName"
    c.json("PATCH", f"/cloud/v2/universes/{args.universe}/places/{args.place}?updateMask={mask}", patch)
    ledger["store"]["description"] = True
    save_ledger(ledger, args.ledger)
    print("  place description updated" + (" and renamed" if args.set_name else ""))
    return 0


def cmd_go_live(c: Client, args, ledger) -> int:
    if not args.owner_approved:
        print("refused: go-live puts real-money items on sale. Re-run with --owner-approved only after the owner says so.")
        return 1
    catalog = shop_catalog()
    missing = [f"{s}.{k}" for s in ("passes", "products") for k in catalog[s] if not (ledger[s].get(k) or {}).get("id")]
    if missing:
        print(f"refused: not created yet: {', '.join(missing)} (run monetization --apply)")
        return 1
    for section in ("passes", "products"):
        for key in catalog[section]:
            entry = ledger[section][key]
            print(f"{'set' if args.apply else 'plan'} on sale: {section}.{key} id={entry['id']}")
            if args.apply:
                if section == "passes":
                    c.form("PATCH", f"/game-passes/v1/universes/{args.universe}/game-passes/{entry['id']}", {"isForSale": True})
                else:
                    c.form("PATCH", f"/developer-products/v2/universes/{args.universe}/developer-products/{entry['id']}", {"isForSale": True})
                entry["forSale"] = True
                save_ledger(ledger, args.ledger)
    if args.apply:
        ids = set_monetization_ids.load({s: {k: ledger[s][k]["id"] for k in catalog[s]} for s in ("passes", "products")})
        set_monetization_ids.write_atomic(set_monetization_ids.TARGET, set_monetization_ids.render(ids))
        print("wrote MonetizationIds.luau: rebuild the installer and reinstall")
    return 0


COMMANDS = {"status": cmd_status, "monetization": cmd_monetization, "audio": cmd_audio, "store": cmd_store, "go-live": cmd_go_live}


def main(argv=None, client: Client | None = None) -> int:
    if (getattr(sys.stdout, "encoding", "") or "").lower().replace("-", "") != "utf8" and hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")  # Windows consoles default to cp1252; names use emoji
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", choices=sorted(COMMANDS))
    p.add_argument("--apply", action="store_true", help="perform the writes (default: plan only)")
    p.add_argument("--universe", type=int, default=UNIVERSE)
    p.add_argument("--place", type=int, default=PLACE)
    p.add_argument("--ledger", type=Path, default=LEDGER)
    p.add_argument("--limit", type=int, default=10, help="audio: maximum uploads this run")
    p.add_argument("--keys", help="audio: comma-separated catalog keys instead of the priority list")
    p.add_argument("--language", default="en", help="store: language code for icon/thumbnails")
    p.add_argument("--set-name", action="store_true", help=f"store: rename the place to {STORE_NAME!r}")
    p.add_argument("--owner-approved", action="store_true", help="go-live only")
    p.add_argument("--via-studio", metavar="STUDIO_ID",
                   help="send requests through Roblox Studio's MCP open_cloud_invoke (no API key needed); "
                        "id from: python tools/studio_mcp.py list_roblox_studios")
    args = p.parse_args(argv)
    if client is None and args.via_studio:
        client = StudioClient(args.via_studio)
    if client is None:
        key = os.environ.get("ROBLOX_API_KEY")
        if not key:
            print("set ROBLOX_API_KEY (or ROBLOX_API_KEY=proxy-injected where a proxy adds the key)")
            return 2
        client = Client(key)
    ledger = load_ledger(args.ledger)
    try:
        return COMMANDS[args.command](client, args, ledger)
    except CloudError as e:
        print(f"error: {e}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
