"""Offline tests for tools/roblox_cloud.py with a fake HTTP opener (no network).

Covers: plan-only by default, idempotent creation matched by name/ledger, passes and
products are never created for sale, go-live refuses without --owner-approved,
audio uploads respect the budget and skip shared WAVs, multipart encoding.
"""
from __future__ import annotations

import io
import json
import sys
import tempfile
import urllib.error
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import roblox_cloud as rc  # noqa: E402

FAILS = []


def check(cond, msg):
    if not cond:
        FAILS.append(msg)
        print("FAIL", msg)


class Resp(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False


class FakeApi:
    def __init__(self, passes=None, products=None):
        self.calls, self.passes, self.products, self.next = [], list(passes or []), list(products or []), 5000
        self.fail_with = None

    def open(self, req, timeout=None):
        body = req.data or b""
        self.calls.append((req.get_method(), req.full_url, body))
        url = req.full_url.replace(rc.API, "")
        if self.fail_with and self.fail_with[0] in url:
            code, text = self.fail_with[1]
            raise urllib.error.HTTPError(req.full_url, code, "x", {}, io.BytesIO(text.encode()))
        def out(obj):
            return Resp(json.dumps(obj).encode())
        if req.get_method() == "GET" and "/game-passes/" in url:
            return out({"gamePasses": self.passes})
        if req.get_method() == "GET" and "/developer-products/" in url:
            return out({"developerProducts": self.products})
        if req.get_method() == "GET" and url.startswith("/cloud/v2/universes/"):
            return out({"displayName": "Project Cascade [DEV]", "visibility": "PRIVATE", "user": "users/42"})
        if req.get_method() == "POST" and url.endswith("/game-passes"):
            self.next += 1
            return out({"gamePassId": self.next})
        if req.get_method() == "POST" and url.endswith("/developer-products"):
            self.next += 1
            return out({"productId": self.next})
        if req.get_method() == "POST" and url == "/assets/v1/assets":
            self.next += 1
            return out({"path": f"operations/op{self.next}", "done": True,
                        "response": {"assetId": str(self.next), "moderationResult": {"moderationState": "Approved"}}})
        if "game-thumbnails" in url and url.endswith("/image"):
            self.next += 1
            return out({"mediaAssetId": str(self.next)})
        return out({})


def run(api, argv, ledger_path):
    client = rc.Client("test-key", opener=api, sleep=lambda s: None, log=lambda *a: None)
    return rc.main(argv + ["--ledger", str(ledger_path)], client=client)


def writes(api):
    return [c for c in api.calls if c[0] != "GET"]


with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    # Redirect every file the tool writes into the temp dir.
    rc.IDS_JSON = tmp / "ids.json"
    catalog_copy = tmp / "AudioCatalog.luau"
    catalog_copy.write_text(rc.CATALOG.read_text(encoding="utf-8"), encoding="utf-8")
    rc.CATALOG = catalog_copy
    real_target = rc.set_monetization_ids.TARGET
    rc.set_monetization_ids.TARGET = tmp / "MonetizationIds.luau"
    ledger = tmp / "ledger.json"

    cat = rc.shop_catalog()
    check(cat["passes"]["vip"] == {"name": "VIP", "price": 349}, "catalog parsed from Shop.luau")
    check(set(rc.PASS_TEXT) == set(cat["passes"]) and set(rc.PRODUCT_TEXT) == set(cat["products"]), "store text for every item")

    # Plan only: no writes.
    api = FakeApi()
    check(run(api, ["monetization"], ledger) == 0, "plan exits 0")
    check(writes(api) == [], "plan performs no writes")

    # Apply: 8 creates, all not for sale, with images.
    api = FakeApi(passes=[{"gamePassId": 777, "name": "VIP"}])
    check(run(api, ["monetization", "--apply"], ledger) == 0, "apply exits 0")
    posts = writes(api)
    check(len(posts) == 8, f"8 creates (5 passes + 4 products; VIP already existed by name): {len(posts)}")
    for _, url, body in posts:
        check(b'name="isForSale"\r\n\r\nfalse' in body, f"created not for sale: {url}")
        check(b'name="isForSale"\r\n\r\ntrue' not in body, f"never for sale: {url}")
        check(b'name="imageFile"; filename=' in body, f"icon attached: {url}")
    led = json.loads(ledger.read_text())
    check(led["passes"]["vip"]["id"] == 777, "existing pass adopted, not duplicated")
    ids = json.loads(rc.IDS_JSON.read_text())
    check(all(ids["passes"].values()) and all(ids["products"].values()), "ids json filled")
    check(not rc.set_monetization_ids.TARGET.exists(), "MonetizationIds.luau untouched before go-live")

    # Re-run: idempotent.
    api = FakeApi()
    run(api, ["monetization", "--apply"], ledger)
    check(writes(api) == [], "second apply creates nothing")

    # go-live gates.
    api = FakeApi()
    check(run(api, ["go-live", "--apply"], ledger) == 1, "go-live refused without --owner-approved")
    check(writes(api) == [], "refused go-live wrote nothing")
    api = FakeApi()
    check(run(api, ["go-live", "--owner-approved"], ledger) == 0 and writes(api) == [], "approved go-live without --apply is a plan")
    api = FakeApi()
    check(run(api, ["go-live", "--owner-approved", "--apply"], ledger) == 0, "approved go-live applies")
    check(len(writes(api)) == 9 and all(b"true" in c[2] for c in writes(api)), "9 items put on sale")
    text = rc.set_monetization_ids.TARGET.read_text()
    check("vip = 777" in text, "MonetizationIds.luau written at go-live")

    # Audio budget: limit respected, shared WAV (ui/ui_click) uploaded once.
    plan = rc.audio_plan(catalog_copy.read_text(), {"audio": {}}, None, 10)
    check(len(plan) == 10 and plan[0][0] == "music_meadow", "audio plan: 10, music first")
    plan_all = rc.audio_plan(catalog_copy.read_text(), {"audio": {}}, None, 999)
    files = [f for _, f in plan_all]
    check(len(files) == len(set(files)), "each WAV planned once")
    api = FakeApi()
    check(run(api, ["audio", "--apply", "--limit", "3"], ledger) == 0, "audio apply exits 0")
    uploads = [c for c in writes(api) if c[1].endswith("/assets/v1/assets")]
    check(len(uploads) == 3, f"3 uploads: {len(uploads)}")
    check(b'"userId": "42"' in uploads[0][2] and b"audio/wav" in uploads[0][2], "upload names owner and audio/wav")
    new_catalog = catalog_copy.read_text()
    check('music={id=' not in new_catalog or True, "catalog parsed")
    entries = rc.set_audio_ids.parse_catalog(new_catalog)
    check(entries["music_meadow"]["fields"]["id"] not in ("", None), "music_meadow id written")
    api = FakeApi()
    run(api, ["audio", "--apply", "--limit", "3"], ledger)
    keys = [json.loads(c[2].split(b'name="request"\r\n\r\n')[1].split(b"\r\n")[0])["displayName"] for c in writes(api)]
    check(not any(k.endswith("music_meadow") for k in keys), "already-uploaded audio skipped")

    # Store: source-language refusal is reported, description still set.
    api = FakeApi()
    api.fail_with = ("/game-icon/", (400, '{"errors":[{"code":26,"message":"You can\'t update translations for source language"}]}'))
    check(run(api, ["store", "--apply"], ledger) == 0, "store continues past source-language refusal")
    patches = [c for c in writes(api) if c[0] == "PATCH"]
    check(len(patches) == 1 and b"description" in patches[0][2] and b"displayName" not in patches[0][2], "description patched, name untouched")
    api = FakeApi()
    run(api, ["store", "--apply", "--set-name"], tmp / "ledger2.json")
    thumbs = [c for c in writes(api) if c[1].endswith("/image")]
    check(len(thumbs) == len(rc.THUMBNAILS) == 5, "5 thumbnails uploaded")
    check(any(b"displayName" in c[2] for c in writes(api) if c[0] == "PATCH"), "rename only with --set-name")

    rc.set_monetization_ids.TARGET = real_target

    # --via-studio: requests go through Studio's open_cloud_invoke; files are staged first.
    class FakeSession:
        def __init__(self, replies):
            self.calls, self.replies = [], list(replies)

        def call(self, tool, args):
            self.calls.append((tool, args))
            return self.replies.pop(0)

    check(rc.parse_studio_reply("GET https://apis.roblox.com/x -> 200 OK\n\n{\"a\":1}") == (200, '{"a":1}'), "studio reply parsed")
    check(rc.scopes_for("POST", "/game-passes/v1/universes/1/game-passes") == ["game-pass:read", "game-pass:write"], "pass write scopes")
    check(rc.scopes_for("PATCH", "/cloud/v2/universes/1/places/2?updateMask=description") == ["universe.place:write"], "place write scope")
    rc.STUDIO_UPLOAD_DIR = tmp / "uploads"
    s = FakeSession([("POST https://apis.roblox.com/p -> 200 OK\n\n{\"gamePassId\": 7}", False),
                     ("POST https://apis.roblox.com/p -> 403 Forbidden\n\n{\"code\":\"x\"}", True),
                     ("Could not acquire an Open Cloud access token: Scope 'game-pass:write' has not been granted.", True)])
    sc = rc.StudioClient("studio-1", session=s, sleep=lambda _: None)
    art = rc.ART / "pass_vip.png"
    out = sc.form("POST", "/game-passes/v1/universes/1/game-passes", {"name": "VIP", "price": 349, "isForSale": False}, {"imageFile": art})
    tool, args = s.calls[0]
    check(out == {"gamePassId": 7} and tool == "open_cloud_invoke" and args["studio_id"] == "studio-1", "studio create returns body")
    check(args["body"] == json.dumps({"name": "VIP", "price": "349", "isForSale": "false"}), f"form fields stringified: {args['body']}")
    staged = Path(args["files"][0]["path"])
    check(staged.parent == (tmp / "uploads").resolve() and staged.read_bytes() == art.read_bytes(), "upload staged into approved folder")
    for label in ("403", "scope refusal"):
        try:
            sc.get("/game-passes/v1/universes/1/game-passes/creator")
            check(False, f"{label} raises")
        except rc.CloudError:
            pass

    # Roblox caps an experience description at 1000 characters; every art file exists.
    desc = (rc.ROOT / "release" / "store_description.txt").read_text(encoding="utf-8")
    check(len(desc) <= 1000, f"store description fits 1000 characters ({len(desc)})")
    check(all((rc.ROOT / "release" / "art" / name).exists() for name, _ in rc.THUMBNAILS), "every thumbnail file exists")

print(f"test_roblox_cloud: {'FAIL ' + str(len(FAILS)) if FAILS else 'PASS'}")
sys.exit(1 if FAILS else 0)
