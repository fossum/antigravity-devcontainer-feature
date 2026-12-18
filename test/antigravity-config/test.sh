#!/bin/sh
set -eu

REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
FEATURE_DIR="$REPO_ROOT/src/antigravity-config"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

assert_eq() {
    if [ "$1" != "$2" ]; then
        fail "expected '$2', got '$1' ($3)"
    fi
}

test_manifest_and_install() {
    manifest="$FEATURE_DIR/devcontainer-feature.json"
    [ -f "$manifest" ] || fail "missing $manifest"

    python3 - "$manifest" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    data = json.load(f)
assert data["id"] == "antigravity-config", data
assert data["postStartCommand"] == "/usr/local/bin/antigravity-sync-config", data
assert data["mounts"][0]["target"] == "/mnt/host-gemini", data
assert data["mounts"][0]["source"] == "${localEnv:HOME}${localEnv:USERPROFILE}/.gemini", data
for opt in ("syncMode", "syncRules", "syncSkills", "syncSettings", "backupOnStart"):
    assert opt in data["options"], f"missing option {opt}"
PY

    tmpdir="$(mktemp -d)"
    trap 'rm -rf "$tmpdir"' EXIT

    PREFIX="$tmpdir" \
    _REMOTE_USER="vscode" \
    _REMOTE_USER_HOME="$tmpdir/home/vscode" \
    SYNCMODE="symlink" \
    SYNCRULES="true" \
    SYNCSKILLS="true" \
    SYNCSETTINGS="true" \
    BACKUPONSTART="true" \
    sh "$FEATURE_DIR/install.sh"

    [ -x "$tmpdir/usr/local/bin/antigravity-sync-config" ] || fail "sync script not executable"
    [ -f "$tmpdir/usr/local/etc/antigravity-sync.env" ] || fail "missing antigravity-sync.env"

    grep -q 'TARGET_USER="vscode"' "$tmpdir/usr/local/etc/antigravity-sync.env" || fail "missing TARGET_USER"
    grep -q 'SYNC_MODE="symlink"' "$tmpdir/usr/local/etc/antigravity-sync.env" || fail "missing SYNC_MODE"

    rm -rf "$tmpdir"
    trap - EXIT
    printf 'PASS: test_manifest_and_install\n'
}

test_manifest_and_install
