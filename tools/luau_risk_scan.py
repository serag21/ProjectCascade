"""Static risk scanner for this repo's Roblox Luau (Python stdlib only, no Luau runtime).

Complements tools/lint_luau.py (undefined globals / module members) with checks
for launch risks that a type checker does not see. It tokenizes Luau (strings,
long brackets, comments, Luau if-expressions) and builds a block tree, so rules
can reason about handler bodies and loop bodies instead of single lines.

Rules (severity):
  remote-unvalidated-param  HIGH    OnServerEvent/OnServerInvoke parameter (after player)
                                    used without type()/typeof() or a validator call
  remote-no-rate-limit      MEDIUM  remote handler body has no visible throttle
  remote-function-server    MEDIUM  OnServerInvoke defined (client can stall the reply path)
  invoke-client             HIGH    :InvokeClient( (an exploiter can hang the server thread)
  datastore-setasync        MEDIUM  SetAsync( (prefer UpdateAsync for profiles / session locks)
  datastore-no-pcall        HIGH    DataStore / OrderedDataStore call not inside pcall
  marketplace-no-pcall      MEDIUM  MarketplaceService web call not inside pcall
  datastore-no-bindtoclose  HIGH    a DataStore is opened but no game:BindToClose anywhere
  receipt-shape             HIGH    ProcessReceipt assigned more than once, or lacks
                                    NotProcessedYet / PurchaseGranted paths
  loop-no-yield             HIGH    `while true do` / `repeat ... until false` with no yield
  server-render-stepped     HIGH    RenderStepped used in a server script
  connect-in-loop           LOW     :Connect( inside a loop body (verify it is disconnected)
  connect-in-remote         MEDIUM  :Connect( inside a remote handler (one per request?)
  client-sends-value        MEDIUM  FireServer/InvokeServer argument named like an
                                    economic value (cash, coins, price, reward, damage...)
  deprecated-api            LOW     wait/spawn/delay globals, Instance.new(class, parent),
                                    :connect(, :Remove()

Suppress a finding with a comment on the same line or the line above:
    -- risk-scan: ignore <rule>[, <rule>...]

Usage:
    python tools/luau_risk_scan.py [paths...] [--json] [--fail-on HIGH|MEDIUM|LOW|none]
Default path: game/. Exit code 1 when a finding at or above --fail-on (default HIGH)
remains after suppressions. Heuristic: a clean scan is not a security proof.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SEVERITY_ORDER = {"LOW": 1, "MEDIUM": 2, "HIGH": 3}
KEYWORDS = {
    "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in", "local",
    "nil", "not", "or", "repeat", "return", "then", "true", "until", "while", "continue",
}
# Tokens after which an `if` is an expression (Luau if-then-else expression).
EXPR_PREV = {"=", "(", ",", "return", "{", "and", "or", "not", "..", "+", "-", "*", "/", "//", "%", "^",
             "==", "~=", "<", ">", "<=", ">=", "[", "+=", "-=", "*=", "/=", "..=", "%=", "^=", "//="}
YIELD_RE = re.compile(r"\b(task\.wait|wait|coroutine\.yield)\s*\(|:Wait\s*\(|:WaitForChild\s*\(|\w+Async\s*\(")
VALIDATOR_RE = re.compile(r"(valid|sanit|check|decode|receive|allow|parse|clamp|verify|assert|is[A-Z_]|finite|normali)", re.I)
THROTTLE_RE = re.compile(r"(allow|rate|throttle|cooldown|bucket|debounce|limit|lastFire|lastRequest|os\.clock|tick\(\))", re.I)
VALUE_NAME_RE = re.compile(r"(cash|coins?|money|gold|gems?|glow|price|cost|reward|damage|amount|xp|score|robux)"
                           r"(amount|value|count|delta|gain)?", re.I)
DATASTORE_METHODS = {"SetAsync", "UpdateAsync", "GetAsync", "IncrementAsync", "RemoveAsync", "GetSortedAsync"}
MARKET_METHODS = {"UserOwnsGamePassAsync", "GetProductInfo", "GetProductInfoAsync", "PlayerOwnsAsset",
                  "PlayerOwnsAssetAsync", "GetPassOwnershipAsync"}
SUPPRESS_RE = re.compile(r"risk-scan:\s*ignore\s+([\w\-, ]+)")


@dataclass
class Token:
    kind: str  # name, kw, op, num, str
    value: str
    line: int


@dataclass
class Block:
    kind: str  # function, if, do, while, for, repeat, exprif, chunk
    start: int  # token index of the opener
    line: int
    end: int = -1  # token index of the closer
    end_line: int = -1
    params: list = field(default_factory=list)
    parent: "Block | None" = None


@dataclass
class Finding:
    rule: str
    severity: str
    file: str
    line: int
    message: str

    def as_dict(self):
        return {"rule": self.rule, "severity": self.severity, "file": self.file, "line": self.line,
                "message": self.message}


def _long_bracket(src: str, i: int):
    """If src[i] starts a long bracket [[ or [=*[, return (level, index after opener)."""
    m = re.match(r"\[(=*)\[", src[i:i + 64])
    if not m:
        return None
    return len(m.group(1)), i + len(m.group(0))


def tokenize(src: str) -> tuple[list[Token], dict[int, set]]:
    tokens: list[Token] = []
    suppress: dict[int, set] = {}
    i, line, n = 0, 1, len(src)
    ops3 = ("...", "..=", "//=")
    ops2 = ("==", "~=", "<=", ">=", "..", "::", "+=", "-=", "*=", "/=", "%=", "^=", "//", "->")
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1; i += 1; continue
        if c in " \t\r":
            i += 1; continue
        if src.startswith("--", i):
            lb = _long_bracket(src, i + 2)
            if lb:
                level, j = lb
                close = "]" + "=" * level + "]"
                k = src.find(close, j)
                k = n if k < 0 else k + len(close)
                text = src[i:k]
            else:
                k = src.find("\n", i)
                k = n if k < 0 else k
                text = src[i:k]
            m = SUPPRESS_RE.search(text)
            if m:
                suppress.setdefault(line, set()).update(r.strip() for r in m.group(1).split(",") if r.strip())
            line += text.count("\n"); i = k; continue
        if c == "[":
            lb = _long_bracket(src, i)
            if lb:
                level, j = lb
                close = "]" + "=" * level + "]"
                k = src.find(close, j)
                k = n if k < 0 else k + len(close)
                tokens.append(Token("str", "<long>", line))
                line += src[i:k].count("\n"); i = k; continue
        if c in "\"'`":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\":
                    j += 1
                elif src[j] == "\n" and c != "`":
                    break
                j += 1
            tokens.append(Token("str", src[i:j + 1], line))
            line += src[i:j + 1].count("\n"); i = j + 1; continue
        if c.isdigit() or (c == "." and i + 1 < n and src[i + 1].isdigit()):
            m = re.match(r"0[xX][0-9a-fA-F_]+|0[bB][01_]+|[0-9_]*\.?[0-9_]+(?:[eE][+-]?[0-9]+)?", src[i:])
            tokens.append(Token("num", m.group(0), line)); i += len(m.group(0)); continue
        if c.isalpha() or c == "_":
            m = re.match(r"[A-Za-z_][A-Za-z0-9_]*", src[i:])
            word = m.group(0)
            tokens.append(Token("kw" if word in KEYWORDS else "name", word, line)); i += len(word); continue
        if src[i:i + 3] in ops3:
            tokens.append(Token("op", src[i:i + 3], line)); i += 3; continue
        if src[i:i + 2] in ops2:
            tokens.append(Token("op", src[i:i + 2], line)); i += 2; continue
        tokens.append(Token("op", c, line)); i += 1
    return tokens, suppress


def build_blocks(tokens: list[Token]) -> list[Block]:
    """Block tree with Luau if-expressions handled. Returns every block (not the chunk)."""
    blocks: list[Block] = []
    chunk = Block("chunk", -1, 0)
    stack = [chunk]
    pending_loop = None
    for idx, tok in enumerate(tokens):
        v = tok.value if tok.kind in ("kw",) else None
        if v is None:
            continue
        prev = tokens[idx - 1].value if idx > 0 else ""
        top = stack[-1]
        if v == "function":
            b = Block("function", idx, tok.line, parent=top)
            # parameter list: function name(params) / function(params)
            j = idx + 1
            while j < len(tokens) and tokens[j].value != "(":
                j += 1
            params, depth = [], 0
            j += 1
            while j < len(tokens):
                t = tokens[j]
                if t.value == "(":
                    depth += 1
                elif t.value == ")":
                    if depth == 0:
                        break
                    depth -= 1
                elif t.kind == "name" and depth == 0 and tokens[j - 1].value in ("(", ","):
                    params.append(t.value)
                j += 1
            b.params = params
            stack.append(b); blocks.append(b)
        elif v == "if":
            expression = prev in EXPR_PREV or (prev in ("then", "else") and top.kind == "exprif")
            b = Block("exprif" if expression else "if", idx, tok.line, parent=top)
            stack.append(b)
            if not expression:
                blocks.append(b)
        elif v == "else" and top.kind == "exprif":
            top.end, top.end_line = idx, tok.line
            stack.pop()
        elif v in ("while", "for"):
            pending_loop = (v, idx, tok.line)
        elif v == "do":
            if pending_loop:
                b = Block(pending_loop[0], pending_loop[1], pending_loop[2], parent=top)
                pending_loop = None
            else:
                b = Block("do", idx, tok.line, parent=top)
            stack.append(b); blocks.append(b)
        elif v == "repeat":
            b = Block("repeat", idx, tok.line, parent=top)
            stack.append(b); blocks.append(b)
        elif v in ("end", "until"):
            while len(stack) > 1 and stack[-1].kind == "exprif":
                stack.pop()  # malformed expression if; recover
            if len(stack) > 1:
                b = stack.pop()
                b.end, b.end_line = idx, tok.line
    build_blocks.unclosed = len(stack) - 1  # 0 for a balanced file (used by the self-test)
    for b in blocks:
        if b.end < 0:
            b.end, b.end_line = len(tokens) - 1, tokens[-1].line if tokens else b.line
    return blocks


def _text(tokens, a, b):
    return " ".join(t.value for t in tokens[a:b + 1])


def _inside_pcall(tokens, blocks, idx) -> bool:
    """True when token idx sits in a function literal passed straight to pcall/xpcall,
    or the call itself is pcall(obj.method, ...) style on the same statement."""
    for b in blocks:
        if b.kind == "function" and b.start < idx < b.end:
            j = b.start - 1
            if j >= 1 and tokens[j].value == "(" and tokens[j - 1].value in ("pcall", "xpcall"):
                return True
    # pcall(store.UpdateAsync, store, ...) style
    j = idx
    while j > 0 and tokens[j].line == tokens[idx].line:
        if tokens[j].value in ("pcall", "xpcall"):
            return True
        j -= 1
    return False


def _loop_escapes(tokens, blocks, loop) -> bool:
    """A break/return that belongs to this loop (not to a nested loop or function)."""
    for j in range(loop.start + 1, loop.end):
        if tokens[j].kind == "kw" and tokens[j].value in ("break", "return"):
            inner = _enclosing(blocks, j, ("while", "for", "repeat", "function"))
            if inner is loop or (tokens[j].value == "return" and inner is not None and inner.kind != "function"):
                return True
    return False


def _enclosing(blocks, idx, kinds):
    best = None
    for b in blocks:
        if b.kind in kinds and b.start < idx < b.end:
            if best is None or b.start > best.start:
                best = b
    return best


class Scanner:
    def __init__(self):
        self.findings: list[Finding] = []
        self.opens_datastore: list[tuple[str, int]] = []
        self.has_bind_to_close = False
        self.receipt_assignments: list[tuple[str, int]] = []

    def add(self, rule, severity, file, line, message, suppress):
        for ln in (line, line - 1):
            if rule in suppress.get(ln, set()) or "all" in suppress.get(ln, set()):
                return
        self.findings.append(Finding(rule, severity, file, line, message))

    def scan_file(self, path: Path, display: str):
        src = path.read_text(encoding="utf-8", errors="replace")
        tokens, suppress = tokenize(src)
        blocks = build_blocks(tokens)
        is_server = ".server." in path.name or "ServerScriptService" in path.as_posix()
        is_client = ".client." in path.name or "StarterPlayer" in path.as_posix() or "StarterGui" in path.as_posix()
        functions = [b for b in blocks if b.kind == "function"]
        named = {}
        for b in functions:
            # local function NAME / function NAME / NAME = function
            if b.start + 1 < len(tokens) and tokens[b.start + 1].kind == "name" and tokens[b.start + 2].value == "(":
                named[tokens[b.start + 1].value] = b
            elif b.start >= 2 and tokens[b.start - 1].value == "=" and tokens[b.start - 2].kind == "name":
                named[tokens[b.start - 2].value] = b

        handlers: list[tuple[Block, str]] = []
        for i, t in enumerate(tokens):
            v = t.value
            # Remote handlers
            if v in ("OnServerEvent", "OnServerInvoke") and i > 0 and tokens[i - 1].value == ".":
                handler = None
                if v == "OnServerEvent" and i + 3 < len(tokens) and tokens[i + 1].value == ":" and tokens[i + 2].value == "Connect":
                    k = i + 4
                    if k < len(tokens) and tokens[k].value == "function":
                        handler = next((b for b in functions if b.start == k), None)
                    elif k < len(tokens) and tokens[k].kind == "name":
                        handler = named.get(tokens[k].value)
                elif v == "OnServerInvoke" and i + 2 < len(tokens) and tokens[i + 1].value == "=":
                    self.add("remote-function-server", "MEDIUM", display, t.line,
                             "OnServerInvoke: prefer RemoteEvents; never InvokeClient back, keep the reply fast", suppress)
                    k = i + 2
                    if tokens[k].value == "function":
                        handler = next((b for b in functions if b.start == k), None)
                    elif tokens[k].kind == "name":
                        handler = named.get(tokens[k].value)
                if handler:
                    handlers.append((handler, v))
            if v == "InvokeClient" and i > 0 and tokens[i - 1].value == ":":
                self.add("invoke-client", "HIGH", display, t.line,
                         "InvokeClient yields on the client: an exploiter can hang this thread forever", suppress)
            definition = i >= 3 and tokens[i - 3].value == "function"  # function store:UpdateAsync(...) double
            if t.kind == "name" and v in DATASTORE_METHODS and i > 0 and tokens[i - 1].value in (":", ".") and not definition:
                if v == "SetAsync":
                    self.add("datastore-setasync", "MEDIUM", display, t.line,
                             "SetAsync overwrites blindly; use UpdateAsync for profiles (session lock, merge)", suppress)
                if not _inside_pcall(tokens, blocks, i) and "test" not in display.lower():
                    self.add("datastore-no-pcall", "HIGH", display, t.line,
                             f"{v} can throw (throttle/outage); wrap in pcall with retry", suppress)
            if t.kind == "name" and v in MARKET_METHODS and i > 0 and tokens[i - 1].value in (":", ".") and not definition:
                if not _inside_pcall(tokens, blocks, i):
                    self.add("marketplace-no-pcall", "MEDIUM", display, t.line,
                             f"{v} is a web call that can throw; wrap in pcall", suppress)
            if v in ("GetDataStore", "GetOrderedDataStore") and i > 0 and tokens[i - 1].value == ":":
                self.opens_datastore.append((display, t.line))
            if v == "BindToClose":
                self.has_bind_to_close = True
            if v == "ProcessReceipt" and i > 0 and tokens[i - 1].value == "." and i + 1 < len(tokens) and tokens[i + 1].value == "=":
                self.receipt_assignments.append((display, t.line))
                k = i + 2
                fn = None
                if tokens[k].value == "function":
                    fn = next((b for b in functions if b.start == k), None)
                elif tokens[k].kind == "name":
                    fn = named.get(tokens[k].value)
                if fn:
                    body = _text(tokens, fn.start, fn.end)
                    if "NotProcessedYet" not in body or "PurchaseGranted" not in body:
                        self.add("receipt-shape", "HIGH", display, t.line,
                                 "ProcessReceipt must return NotProcessedYet on failure and PurchaseGranted only after the grant is saved",
                                 suppress)
            if v == "RenderStepped" and is_server:
                self.add("server-render-stepped", "HIGH", display, t.line, "RenderStepped does not exist on the server", suppress)
            if t.kind == "name" and v in ("wait", "spawn", "delay") and (i == 0 or tokens[i - 1].value not in (".", ":")) \
                    and i + 1 < len(tokens) and tokens[i + 1].value == "(" and (i == 0 or tokens[i - 1].value != "function"):
                self.add("deprecated-api", "LOW", display, t.line, f"global {v}() is deprecated; use task.{v}()", suppress)
            if v == "connect" and i > 0 and tokens[i - 1].value == ":":
                self.add("deprecated-api", "LOW", display, t.line, ":connect is deprecated; use :Connect", suppress)
            if v == "Remove" and i > 0 and tokens[i - 1].value == ":" and i + 2 < len(tokens) and tokens[i + 2].value == ")":
                self.add("deprecated-api", "LOW", display, t.line, ":Remove() is deprecated; use :Destroy()", suppress)
            if v == "new" and i > 1 and tokens[i - 1].value == "." and tokens[i - 2].value == "Instance" and i + 3 < len(tokens) \
                    and tokens[i + 1].value == "(" and tokens[i + 2].kind == "str" and tokens[i + 3].value == ",":
                self.add("deprecated-api", "LOW", display, t.line,
                         "Instance.new(class, parent) parents before properties are set; set Parent last", suppress)
            if v == "Connect" and i > 0 and tokens[i - 1].value == ":":
                loop = _enclosing(blocks, i, ("while", "for", "repeat"))
                fn = _enclosing(blocks, i, ("function",))
                if loop and (fn is None or loop.start > fn.start):
                    self.add("connect-in-loop", "LOW", display, t.line,
                             "Connect inside a loop: make sure each connection is disconnected or its instance destroyed",
                             suppress)
            if v in ("FireServer", "InvokeServer") and i > 0 and tokens[i - 1].value == ":":
                # inspect the call's argument tokens
                depth, j, args = 0, i + 1, []
                while j < len(tokens):
                    if tokens[j].value in ("(", "{", "["):
                        depth += 1
                    elif tokens[j].value in (")", "}", "]"):
                        depth -= 1
                        if depth == 0:
                            break
                    elif depth >= 1:
                        args.append(tokens[j])
                    j += 1
                # identifiers and table keys only: a string literal like {op = "cash"} names an
                # action, which the server dispatches on; a key/variable carries a value.
                names = [a.value for a in args if a.kind == "name"]
                hit = next((nm for nm in names if VALUE_NAME_RE.fullmatch(nm)), None)
                if hit and is_client:
                    self.add("client-sends-value", "MEDIUM", display, t.line,
                             f"client sends '{hit}' to the server; the server must recompute values, never trust them",
                             suppress)
            if t.kind == "kw" and v == "while" and i + 2 < len(tokens) and tokens[i + 1].value == "true" and tokens[i + 2].value == "do":
                loop = next((b for b in blocks if b.kind == "while" and b.start == i), None)
                if loop and not _loop_escapes(tokens, blocks, loop) and not YIELD_RE.search(_text(tokens, loop.start, loop.end).replace(" (", "(")):
                    self.add("loop-no-yield", "HIGH", display, t.line,
                             "while true loop without a yield freezes the server/client", suppress)
            if t.kind == "kw" and v == "until" and i + 1 < len(tokens) and tokens[i + 1].value == "false":
                loop = next((b for b in blocks if b.kind == "repeat" and b.end == i), None)
                if loop and not _loop_escapes(tokens, blocks, loop) and not YIELD_RE.search(_text(tokens, loop.start, loop.end).replace(" (", "(")):
                    self.add("loop-no-yield", "HIGH", display, loop.line,
                             "repeat...until false without a yield freezes the server/client", suppress)

        for handler, kind in handlers:
            body = _text(tokens, handler.start, handler.end)
            compact = body.replace(" ", "")
            params = handler.params[1:]  # first parameter is the player
            for p in params:
                if p in ("_", "..."):
                    continue
                typed = re.search(rf"\b(type|typeof)\(\s*{re.escape(p)}\b", compact.replace("(", "( ").replace("( ", "(")) \
                    or re.search(rf"(type|typeof)\({re.escape(p)}[),.\[]", compact)
                validated = False
                for m in re.finditer(rf"(\w+(?:[.:]\w+)*)\(([^()]*\b{re.escape(p)}\b[^()]*)\)", body.replace(" ( ", "(").replace(" ) ", ")").replace(" , ", ",")):
                    if VALIDATOR_RE.search(m.group(1).split(".")[-1].split(":")[-1]):
                        validated = True
                        break
                used = re.search(rf"\b{re.escape(p)}\b", " ".join(t.value for t in tokens[handler.start + 1:handler.end])
                                 .split(")", 1)[-1])
                if used and not typed and not validated:
                    self.add("remote-unvalidated-param", "HIGH", display, handler.line,
                             f"{kind} handler parameter '{p}' is never type-checked or validated", suppress)
            if not THROTTLE_RE.search(compact):
                self.add("remote-no-rate-limit", "MEDIUM", display, handler.line,
                         f"{kind} handler has no visible rate limit/cooldown", suppress)
            for j in range(handler.start, handler.end):
                if tokens[j].value == "Connect" and tokens[j - 1].value == ":":
                    inner = _enclosing(blocks, j, ("function",))
                    if inner is handler or (inner and inner.parent is handler):
                        self.add("connect-in-remote", "MEDIUM", display, tokens[j].line,
                                 "Connect inside a remote handler can add one connection per request", suppress)

    def finish(self):
        if self.opens_datastore and not self.has_bind_to_close:
            file, line = self.opens_datastore[0]
            self.findings.append(Finding("datastore-no-bindtoclose", "HIGH", file, line,
                                         "DataStore opened but no game:BindToClose: shutdown can drop unsaved data"))
        if len(self.receipt_assignments) > 1:
            for file, line in self.receipt_assignments[1:]:
                self.findings.append(Finding("receipt-shape", "HIGH", file, line,
                                             "ProcessReceipt assigned more than once; only the last callback is used"))


def iter_files(paths):
    for p in paths:
        p = Path(p)
        if p.is_file() and p.suffix in (".luau", ".lua"):
            yield p
        elif p.is_dir():
            yield from sorted(x for x in p.rglob("*") if x.suffix in (".luau", ".lua"))


def scan(paths) -> list[Finding]:
    scanner = Scanner()
    for f in iter_files(paths):
        try:
            display = f.resolve().relative_to(ROOT).as_posix()
        except ValueError:
            display = f.as_posix()
        scanner.scan_file(f, display)
    scanner.finish()
    scanner.findings.sort(key=lambda x: (-SEVERITY_ORDER[x.severity], x.file, x.line, x.rule))
    return scanner.findings


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("paths", nargs="*", default=[str(ROOT / "game")])
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--fail-on", default="HIGH", choices=["HIGH", "MEDIUM", "LOW", "none"])
    args = ap.parse_args(argv)
    findings = scan(args.paths)
    if args.json:
        print(json.dumps([f.as_dict() for f in findings], indent=2))
    else:
        for f in findings:
            print(f"{f.severity:<6} {f.rule:<26} {f.file}:{f.line}  {f.message}")
        counts = {s: sum(1 for f in findings if f.severity == s) for s in SEVERITY_ORDER}
        print(f"luau_risk_scan: {len(findings)} findings (HIGH {counts['HIGH']}, MEDIUM {counts['MEDIUM']}, "
              f"LOW {counts['LOW']}); heuristic, not a security proof")
    if args.fail_on == "none":
        return 0
    threshold = SEVERITY_ORDER[args.fail_on]
    return 1 if any(SEVERITY_ORDER[f.severity] >= threshold for f in findings) else 0


if __name__ == "__main__":
    sys.exit(main())
