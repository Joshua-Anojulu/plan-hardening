#!/usr/bin/env bash
# plain-api-runner.sh — the ONE implementation behind every plan-only reviewer.
#
# `plain-api` is not an adapter id. This file serves the `ollama`, `openrouter` and
# `openai-compatible` rows via declarative mappings below.
#
# THREE PHASES, and the phase boundaries are the security model (REVIEWERS.md invariant 4b):
#   transport   (this file) one request to a validated, pinned peer. No retries, no redirects,
#                           no provider fallback, no streaming, no second request.
#   extraction  (this file) writes ONLY inside its own unique capture directory.
#   application (the SKILL, not this file) writes PLAN_FILE / LOG_FILE.
# This runner never writes PLAN_FILE or LOG_FILE. If it ever does, the acceptance test's
# no-write-outside-capture assertion is what should catch it.
#
# What this file does NOT claim: that the endpoint has no server-side tools, or that Claude
# behaves safely with the text it returns. The first is unknowable from here; the second is a
# skill policy, tested separately.
#
# Subcommands:
#   profiles                                   list profiles + DERIVED trust/selection
#   resolve   <profile-id>                     print resolved config as JSON
#   review    <profile-id> <prompt-file> <capture-dir>
#
# Exit: 0 ok | 1 request/protocol failure | 2 blocked (config, deps, validation)
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILES="${REVIEWER_PROFILES:-$HOME/.claude/skills/reviewer-endpoints.toml}"
RUNNER_VERSION="1"

PY=python3; command -v python3 >/dev/null 2>&1 || PY=python
command -v "$PY" >/dev/null 2>&1 || {
  echo "plain-api-runner: no python interpreter — failing closed" >&2; exit 2; }

CMD="${1:?usage: plain-api-runner.sh <profiles|resolve|review> ...}"; shift

"$PY" - "$CMD" "$PROFILES" "$RUNNER_VERSION" "$@" <<'PYEOF'
import hashlib, ipaddress, json, os, socket, ssl, sys, urllib.parse

try:
    import tomllib
except ImportError:
    print("plain-api-runner: no TOML parser — failing closed, not regex-parsing", file=sys.stderr)
    sys.exit(2)

cmd, profiles_path, runner_version, *rest = sys.argv[1:]

def block(msg):
    print(f"plain-api-runner: {msg}", file=sys.stderr)
    sys.exit(2)

# ── Declarative per-adapter mappings ────────────────────────────────────────────
# Everything transport-shaped lives here so adding a provider is data, not code.
ADAPTERS = {
    "ollama": {
        "path": "/api/chat",
        "auth": None,
        "audited_origin": None,          # loopback is validated structurally instead
        "body": lambda model, prompt: {
            "model": model,
            "messages": [{"role": "user", "content": prompt}],
            "stream": False,
        },
        "extract": lambda d: d["message"]["content"],
        "allow_plain_http_loopback": True,
        "qualifying": True,              # local, pinned, not routed
    },
    "openrouter": {
        "path": "/chat/completions",
        "auth": "bearer",
        "audited_origin": "https://openrouter.ai",
        "body": lambda model, prompt: {
            "model": model,
            "messages": [{"role": "user", "content": prompt}],
            "stream": False,
        },
        "extract": lambda d: d["choices"][0]["message"]["content"],
        "allow_plain_http_loopback": False,
        "qualifying": True,              # audited mapping; still requires routing_policy=direct
    },
    "openai-compatible": {
        "path": "/chat/completions",
        "auth": "bearer",
        "audited_origin": None,
        "body": lambda model, prompt: {
            "model": model,
            "messages": [{"role": "user", "content": prompt}],
            "stream": False,
        },
        "extract": lambda d: d["choices"][0]["message"]["content"],
        "allow_plain_http_loopback": False,
        # PERMANENTLY non-qualifying: an arbitrary endpoint's model name is provider
        # attestation, not observation. It can simply lie. Usable, never able to license
        # a cross-model provenance claim.
        "qualifying": False,
    },
}
MAX_RESPONSE_BYTES = 2 * 1024 * 1024
CONNECT_TIMEOUT = 15
# Overridable because local inference is an order of magnitude slower than a hosted endpoint:
# an 8B reasoning model took 53s to answer with a single word, so a full plan review needs far
# more headroom than a cloud round. Still a hard ceiling — never unbounded.
READ_TIMEOUT = int(os.environ.get("REVIEWER_READ_TIMEOUT", "180"))

# ── §3 Origin validation: structural, never textual ─────────────────────────────
def validate_origin(base_url, adapter):
    """Returns (scheme, host, port, pinned_ip, canonical_origin, base_path). Fails closed."""
    try:
        u = urllib.parse.urlsplit(base_url)
    except ValueError as e:
        block(f"unparseable base_url: {e}")

    if u.scheme not in ("http", "https"):
        block(f"scheme {u.scheme!r} not permitted (http/https only)")
    if u.username or u.password:
        block("base_url must not contain userinfo")
    if u.query or u.fragment:
        block("base_url must not contain a query or fragment")
    host = u.hostname
    if not host:
        block("base_url has no host")
    if host.endswith("."):
        block("trailing-dot host is ambiguous; rejected")

    port = u.port or (443 if u.scheme == "https" else 80)
    if not (0 < port < 65536):
        block(f"invalid port {port}")

    # Loopback qualifies ONLY as a numeric literal. Names are refused outright so that DNS
    # never participates in a trust decision — this is what closes DNS rebinding.
    is_numeric_loopback = False
    try:
        ip = ipaddress.ip_address(host)
        is_numeric_loopback = ip.is_loopback
    except ValueError:
        ip = None  # a name, not a literal

    if u.scheme == "http":
        if not (is_numeric_loopback and ADAPTERS[adapter]["allow_plain_http_loopback"]):
            block("plain HTTP is permitted only for numeric-literal loopback on ollama; "
                  "use https")

    audited = ADAPTERS[adapter]["audited_origin"]
    canonical = f"{u.scheme}://{host}" + ("" if u.port is None else f":{u.port}")
    if audited is not None and canonical != audited:
        block(f"origin {canonical} is not the audited origin {audited} for {adapter}")

    # Resolve ONCE and pin the numeric peer, closing the resolve/connect race.
    if ip is not None:
        pinned = host
    else:
        try:
            infos = socket.getaddrinfo(host, port, proto=socket.IPPROTO_TCP)
        except socket.gaierror as e:
            block(f"cannot resolve {host}: {e}")
        pinned = infos[0][4][0]
        # A name that resolves to loopback does NOT earn loopback trust.
        if ipaddress.ip_address(pinned).is_loopback and u.scheme == "http":
            block("hostname resolves to loopback but loopback trust requires a numeric literal")

    # The base_url's PATH is part of the endpoint, not decoration. Dropping it made every
    # versioned endpoint unreachable: "https://api.deepseek.com/v1" + "/chat/completions"
    # was requested as "/chat/completions" and 404s. Normalise to "" or "/prefix".
    base_path = u.path.rstrip("/")
    return u.scheme, host, port, pinned, canonical, base_path

# ── §2 Profiles: trust and selection are DERIVED, never read from the file ──────
def load_profiles():
    if not os.path.exists(profiles_path):
        return {}
    try:
        with open(profiles_path, "rb") as fh:
            doc = tomllib.load(fh)
    except Exception as e:
        block(f"cannot parse {profiles_path}: {e}")
    return doc.get("profile", {}) or {}

REQUIRED = ("adapter", "base_url", "model", "routing_policy")

def derive(pid, p):
    """Derive trust + selection. A profile may RESTRICT, never escalate."""
    for f in REQUIRED:
        if f not in p:
            block(f"profile {pid!r} missing required field {f!r}")
    adapter = p["adapter"]
    if adapter not in ADAPTERS:
        block(f"profile {pid!r} names unknown adapter {adapter!r}")

    scheme, host, port, pinned, canonical, base_path = validate_origin(p["base_url"], adapter)

    trust, selection = "custom", "explicit-only"
    if adapter == "ollama":
        try:
            if ipaddress.ip_address(host).is_loopback:
                trust, selection = "builtin", "auto"
        except ValueError:
            pass
    elif adapter == "openrouter" and canonical == ADAPTERS["openrouter"]["audited_origin"]:
        trust, selection = "builtin", "auto"

    # Stated selection may only restrict. Claiming more than derivation grants is malformed —
    # a user-editable file that declares its own privilege is a self-signed certificate.
    stated = p.get("selection", selection)
    if stated not in ("auto", "explicit-only"):
        block(f"profile {pid!r} has invalid selection {stated!r}")
    if stated == "auto" and selection == "explicit-only":
        block(f"profile {pid!r} claims selection=auto but derivation grants explicit-only")
    effective = "explicit-only" if "explicit-only" in (stated, selection) else "auto"

    qualifying = ADAPTERS[adapter]["qualifying"] and p.get("routing_policy") == "direct"

    return {
        "profile": pid, "adapter": adapter, "trust": trust, "selection": effective,
        "canonical_origin": canonical, "scheme": scheme, "host": host, "port": port,
        "pinned_ip": pinned, "base_path": base_path,
        "model": p["model"], "routing_policy": p["routing_policy"],
        "credential_env": p.get("credential_env"), "qualifying": qualifying,
        "consent": p.get("consent"),
        # base_path is IN the fingerprint: two profiles differing only by path are different
        # endpoints, and the fingerprint is what validate-attempt-plainapi.sh compares.
        "fingerprint": hashlib.sha256(
            f"{runner_version}|{canonical}{base_path}|{adapter}|{p['model']}|{p['routing_policy']}"
            .encode()).hexdigest(),
    }

def resolve(pid):
    profiles = load_profiles()
    if pid not in profiles:
        block(f"no profile {pid!r} in {profiles_path}")
    return derive(pid, profiles[pid])

# ── Subcommands ────────────────────────────────────────────────────────────────
if cmd == "profiles":
    profiles = load_profiles()
    autos = {}
    for pid, p in profiles.items():
        d = derive(pid, p)
        print(f"{pid:24} {d['adapter']:20} trust={d['trust']:8} selection={d['selection']:14} "
              f"qualifying={d['qualifying']}")
        if d["selection"] == "auto":
            autos.setdefault(d["adapter"], []).append(pid)
    # Ambiguity fails CLOSED rather than picking one.
    for adapter, ids in autos.items():
        if len(ids) > 1:
            block(f"ambiguous auto-eligible profiles for {adapter}: {', '.join(ids)}")
    sys.exit(0)

if cmd == "resolve":
    if not rest:
        block("usage: resolve <profile-id>")
    print(json.dumps(resolve(rest[0]), indent=2))
    sys.exit(0)

if cmd != "review":
    block(f"unknown subcommand {cmd!r}")

if len(rest) < 3:
    block("usage: review <profile-id> <prompt-file> <capture-dir>")
pid, prompt_file, capture_dir = rest[0], rest[1], rest[2]
cfg = resolve(pid)

os.makedirs(capture_dir, exist_ok=True)
prompt = open(prompt_file, encoding="utf-8").read()

# Extraction phase may write ONLY inside capture_dir. Enforced here by construction:
# every path this script writes is built from capture_dir and a fixed basename.
def capture_write(name, text):
    if os.path.sep in name or (os.path.altsep and os.path.altsep in name) or ".." in name:
        block(f"refusing non-fixed capture name {name!r}")
    with open(os.path.join(capture_dir, name), "w", encoding="utf-8") as fh:
        fh.write(text)

adapter = ADAPTERS[cfg["adapter"]]
body = json.dumps(adapter["body"](cfg["model"], prompt)).encode()
headers = {"Content-Type": "application/json", "Content-Length": str(len(body)),
           "Host": cfg["host"], "Accept": "application/json"}
if adapter["auth"] == "bearer":
    env = cfg.get("credential_env")
    if not env:
        block(f"profile {pid!r} needs credential_env for {cfg['adapter']}")
    secret = os.environ.get(env)
    if not secret:
        block(f"env var {env} is unset or empty")
    headers["Authorization"] = f"Bearer {secret}"

capture_write("request-meta.json", json.dumps({
    "profile": pid, "adapter": cfg["adapter"], "canonical_origin": cfg["canonical_origin"],
    "pinned_ip": cfg["pinned_ip"], "model": cfg["model"], "qualifying": cfg["qualifying"],
    "fingerprint": cfg["fingerprint"], "request_id": hashlib.sha256(body).hexdigest()[:16],
}, indent=2))

# ── Transport: exactly one request. No redirect following, no retry, no fallback. ──
import http.client
conn = None
try:
    if cfg["scheme"] == "https":
        ctx = ssl.create_default_context()
        raw = socket.create_connection((cfg["pinned_ip"], cfg["port"]), CONNECT_TIMEOUT)
        sock = ctx.wrap_socket(raw, server_hostname=cfg["host"])   # SNI/cert vs NAME, connect to PINNED ip
        # create_connection leaves CONNECT_TIMEOUT on the socket for every later operation, so
        # without this the connect budget silently governs the READ and a slow model looks like
        # a network failure at 15s.
        sock.settimeout(READ_TIMEOUT)
        conn = http.client.HTTPSConnection(cfg["host"], cfg["port"], timeout=READ_TIMEOUT)
        conn.sock = sock
    else:
        conn = http.client.HTTPConnection(cfg["pinned_ip"], cfg["port"], timeout=READ_TIMEOUT)
    conn.request("POST", cfg["base_path"] + adapter["path"], body=body, headers=headers)
    resp = conn.getresponse()
    status = resp.status
    payload = resp.read(MAX_RESPONSE_BYTES + 1)
except Exception as e:
    capture_write("stderr.txt", f"transport error: {type(e).__name__}: {e}\n")
    print("network", file=sys.stderr)
    sys.exit(1)
finally:
    if conn is not None:
        try: conn.close()
        except Exception: pass

if len(payload) > MAX_RESPONSE_BYTES:
    capture_write("stderr.txt", f"response exceeded {MAX_RESPONSE_BYTES} bytes\n")
    print("protocol", file=sys.stderr)
    sys.exit(1)

capture_write("response-raw.txt", payload.decode("utf-8", errors="replace"))
capture_write("http-status.txt", str(status))

# A 3xx is NOT followed. Redirects are a class of failure here, not a control-flow feature.
if 300 <= status < 400:
    capture_write("stderr.txt", f"refusing to follow redirect (HTTP {status})\n")
    print("protocol", file=sys.stderr); sys.exit(1)
CLASS = {401: "auth", 403: "auth", 429: "quota", 400: "invalid-args", 404: "invalid-args",
         408: "timeout", 500: "unknown", 502: "network", 503: "network", 504: "timeout"}
if status != 200:
    capture_write("stderr.txt", f"HTTP {status}\n")
    print(CLASS.get(status, "unknown"), file=sys.stderr); sys.exit(1)

try:
    doc = json.loads(payload)
    text = adapter["extract"](doc)
except Exception as e:
    capture_write("stderr.txt", f"cannot extract critique: {type(e).__name__}: {e}\n")
    print("protocol", file=sys.stderr); sys.exit(1)

if not isinstance(text, str) or not text.strip():
    capture_write("stderr.txt", "empty critique\n")
    print("protocol", file=sys.stderr); sys.exit(1)

# The critique is DATA. Nothing in it is executed, resolved or fetched — not a path, not a
# URL, not a command. It is written to one fixed capture filename and nothing else.
capture_write("verdict.txt", text)
sys.exit(0)
PYEOF
