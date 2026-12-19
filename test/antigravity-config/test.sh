#!/bin/sh
set -eu

REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
FEATURE_DIR="$REPO_ROOT/src/antigravity-config"
SYNC_SCRIPT="$FEATURE_DIR/sync-config.sh"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

assert_eq() {
    if [ "$1" != "$2" ]; then
        fail "expected '$2', got '$1' ($3)"
    fi
}

cleanup_dir() {
    if [ -d "$1" ]; then
        chmod -R u+rwX "$1" 2>/dev/null || true
        rm -rf "$1"
    fi
}

write_env() {
    env_file="$1"
    target_home="$2"
    sync_mode="$3"
    sync_rules="${4:-true}"
    sync_skills="${5:-true}"
    sync_settings="${6:-true}"
    backup_on_start="${7:-true}"
    cat > "$env_file" <<EOF
TARGET_USER="$(id -un)"
TARGET_HOME="$target_home"
SYNC_MODE="$sync_mode"
SYNC_RULES="$sync_rules"
SYNC_SKILLS="$sync_skills"
SYNC_SETTINGS="$sync_settings"
BACKUP_ON_START="$backup_on_start"
EOF
}

populate_host() {
    host_dir="$1"
    mkdir -p "$host_dir/config/rules" \
             "$host_dir/config/skills/s1" \
             "$host_dir/antigravity/skills/s2" \
             "$host_dir/antigravity/global_workflows" \
             "$host_dir/antigravity-cli" \
             "$host_dir/cache"
    printf '# Global\n' > "$host_dir/GEMINI.md"
    printf 'rule 1\n' > "$host_dir/config/rules/r1.md"
    printf 'skill 1\n' > "$host_dir/config/skills/s1/SKILL.md"
    printf 'skill 2\n' > "$host_dir/antigravity/skills/s2/SKILL.md"
    printf 'workflow 1\n' > "$host_dir/antigravity/global_workflows/w1.md"
    printf '{"userSettings":{"globalPermissionGrants":{"allow":["command(git status)"]}}}\n' > "$host_dir/config/config.json"
    printf '{"allow":["git status"]}\n' > "$host_dir/antigravity-cli/settings.json"
    printf '{"mcpServers":{}}\n' > "$host_dir/config/mcp_config.json"
    printf 'ephemeral\n' > "$host_dir/cache/tmp"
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

    cleanup_dir "$tmpdir"
    printf 'PASS: test_manifest_and_install\n'
}

test_executable_scripts() {
    [ -x "$FEATURE_DIR/install.sh" ] || fail "install.sh must be executable"
    [ -x "$REPO_ROOT/test/antigravity-config/test.sh" ] || fail "test.sh must be executable"
    printf 'PASS: test_executable_scripts\n'
}

test_missing_host_mount() {
    tmpdir="$(mktemp -d)"
    write_env "$tmpdir/env" "$tmpdir/home" "symlink"
    stderr_out="$(ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$tmpdir/does-not-exist" sh "$SYNC_SCRIPT" 2>&1)" || fail "should exit 0 on missing host mount"
    [ -n "$stderr_out" ] || fail "expected warning on missing host mount"
    [ ! -L "$tmpdir/home/.gemini/GEMINI.md" ] || fail "should not create dangling symlink"
    cleanup_dir "$tmpdir"
    printf 'PASS: test_missing_host_mount\n'
}

test_empty_host_mount_warns_and_exits_zero() {
    tmpdir="$(mktemp -d)"
    mkdir -p "$tmpdir/empty-host"
    write_env "$tmpdir/env" "$tmpdir/home" "symlink"
    stderr_out="$(ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$tmpdir/empty-host" sh "$SYNC_SCRIPT" 2>&1 >/dev/null)" || fail "should exit 0 on empty host mount"
    [ -n "$stderr_out" ] || fail "expected warning on empty host mount"
    [ ! -d "$tmpdir/home/.gemini" ] || fail "should not create .gemini when host mount is empty"
    cleanup_dir "$tmpdir"
    printf 'PASS: test_empty_host_mount_warns_and_exits_zero\n'
}

test_symlink_mode_and_writeback() {
    tmpdir="$(mktemp -d)"
    host="$tmpdir/host-gemini"
    home="$tmpdir/home"
    populate_host "$host"
    write_env "$tmpdir/env" "$home" "symlink"

    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"

    for rel in GEMINI.md config/rules config/skills antigravity/skills antigravity/global_workflows config/config.json antigravity-cli/settings.json; do
        [ -L "$home/.gemini/$rel" ] || fail "expected symlink for $rel"
    done

    [ ! -e "$home/.gemini/config/mcp_config.json" ] || fail "mcp_config.json must not be synced"
    [ ! -e "$home/.gemini/cache" ] || fail "cache must not be synced"

    printf 'updated from container\n' >> "$home/.gemini/GEMINI.md"
    grep -q 'updated from container' "$host/GEMINI.md" || fail "write-back to host GEMINI.md failed"

    cleanup_dir "$tmpdir"
    printf 'PASS: test_symlink_mode_and_writeback\n'
}

test_idempotent_rerun() {
    tmpdir="$(mktemp -d)"
    host="$tmpdir/host-gemini"
    home="$tmpdir/home"
    populate_host "$host"
    write_env "$tmpdir/env" "$home" "symlink"

    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"
    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"

    [ -L "$home/.gemini/GEMINI.md" ] || fail "GEMINI.md should remain symlink"
    [ ! -e "$home/.gemini/GEMINI.md.local.bak" ] || fail "should not create .local.bak for existing symlink"

    cleanup_dir "$tmpdir"
    printf 'PASS: test_idempotent_rerun\n'
}

test_preexisting_local_backup() {
    tmpdir="$(mktemp -d)"
    host="$tmpdir/host-gemini"
    home="$tmpdir/home"
    populate_host "$host"
    mkdir -p "$home/.gemini"
    printf 'local-only\n' > "$home/.gemini/GEMINI.md"
    write_env "$tmpdir/env" "$home" "symlink"

    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"

    [ -L "$home/.gemini/GEMINI.md" ] || fail "GEMINI.md should be symlink after sync"
    [ -f "$home/.gemini/GEMINI.md.local.bak" ] || fail "missing GEMINI.md.local.bak"
    grep -q 'local-only' "$home/.gemini/GEMINI.md.local.bak" || fail "local.bak content mismatch"

    cleanup_dir "$tmpdir"
    printf 'PASS: test_preexisting_local_backup\n'
}

test_rolling_backups() {
    tmpdir="$(mktemp -d)"
    host="$tmpdir/host-gemini"
    home="$tmpdir/home"
    populate_host "$host"
    mkdir -p "$host/.backups"
    for i in 1 2 3 4 5 6; do
        printf '{"old":%s}\n' "$i" > "$host/.backups/config.json.2026010100000$i"
        printf '{"old":%s}\n' "$i" > "$host/.backups/settings.json.2026010100000$i"
    done
    write_env "$tmpdir/env" "$home" "symlink" "true" "true" "true" "true"

    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"

    cfg_count="$(ls -1 "$host/.backups"/config.json.* | wc -l | tr -d ' ')"
    assert_eq "$cfg_count" "5" "rolling config.json backup count should be pruned to 5"
    [ ! -e "$host/.backups/config.json.20260101000001" ] || fail "oldest config.json backup should be pruned"

    count="$(ls -1 "$host/.backups"/settings.json.* | wc -l | tr -d ' ')"
    assert_eq "$count" "5" "rolling backup count should be pruned to 5"
    [ ! -e "$host/.backups/settings.json.20260101000001" ] || fail "oldest backup should be pruned"

    cleanup_dir "$tmpdir"
    printf 'PASS: test_rolling_backups\n'
}

test_backup_pruning_spaces_and_nontimestamp() {
    tmpdir="$(mktemp -d)"
    host="$tmpdir/host gemini"
    home="$tmpdir/home"
    populate_host "$host"
    mkdir -p "$host/.backups"
    printf 'keep-me\n' > "$host/.backups/config.json.bak"
    printf 'keep-me\n' > "$host/.backups/settings.json.bak"
    for i in 1 2 3 4 5 6; do
        printf '{"old":%s}\n' "$i" > "$host/.backups/config.json.2026010100000$i"
        printf '{"old":%s}\n' "$i" > "$host/.backups/settings.json.2026010100000$i"
    done
    write_env "$tmpdir/env" "$home" "symlink" "true" "true" "true" "true"

    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"

    [ -f "$host/.backups/config.json.bak" ] || fail "non-timestamp file config.json.bak should not be touched"
    [ -f "$host/.backups/settings.json.bak" ] || fail "non-timestamp file settings.json.bak should not be touched"
    cfg_count="$(ls -1 "$host/.backups"/config.json.[0-9]* | wc -l | tr -d ' ')"
    assert_eq "$cfg_count" "5" "timestamped config.json backups should be pruned to 5"
    count="$(ls -1 "$host/.backups"/settings.json.[0-9]* | wc -l | tr -d ' ')"
    assert_eq "$count" "5" "timestamped backups should be pruned to 5"

    cleanup_dir "$tmpdir"
    printf 'PASS: test_backup_pruning_spaces_and_nontimestamp\n'
}

test_nonwritable_host_backup_nonfatal() {
    if [ "$(id -u)" -eq 0 ]; then
        printf 'SKIP: test_nonwritable_host_backup_nonfatal (running as root)\n'
        return 0
    fi
    tmpdir="$(mktemp -d)"
    host="$tmpdir/host-gemini"
    home="$tmpdir/home"
    populate_host "$host"
    chmod 0555 "$host"
    write_env "$tmpdir/env" "$home" "symlink" "true" "true" "true" "true"

    stderr_out="$(ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT" 2>&1 >/dev/null)" || fail "non-writable host should not fail sync"
    [ -n "$stderr_out" ] || fail "expected warning when backup fails"
    [ -L "$home/.gemini/GEMINI.md" ] || fail "symlinks should still be created when backup fails"

    cleanup_dir "$tmpdir"
    printf 'PASS: test_nonwritable_host_backup_nonfatal\n'
}

test_copy_and_readonly_modes() {
    tmpdir="$(mktemp -d)"
    host="$tmpdir/host-gemini"
    home_copy="$tmpdir/home-copy"
    home_ro="$tmpdir/home-ro"
    populate_host "$host"

    write_env "$tmpdir/env-copy" "$home_copy" "copy"
    ANTIGRAVITY_ENV_FILE="$tmpdir/env-copy" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"

    [ -f "$home_copy/.gemini/GEMINI.md" ] && [ ! -L "$home_copy/.gemini/GEMINI.md" ] || fail "copy mode should create regular file"
    printf 'container-only\n' >> "$home_copy/.gemini/GEMINI.md"
    if grep -q 'container-only' "$host/GEMINI.md"; then
        fail "copy mode should not mutate host"
    fi

    write_env "$tmpdir/env-ro" "$home_ro" "readonly"
    ANTIGRAVITY_ENV_FILE="$tmpdir/env-ro" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"

    [ -f "$home_ro/.gemini/GEMINI.md" ] && [ ! -L "$home_ro/.gemini/GEMINI.md" ] || fail "readonly mode should create regular file"
    python3 -c 'import os, stat, sys; mode = os.stat(sys.argv[1]).st_mode; assert not (mode & (stat.S_IWUSR | stat.S_IWGRP | stat.S_IWOTH)), oct(mode)' "$home_ro/.gemini/GEMINI.md"

    cleanup_dir "$tmpdir"
    printf 'PASS: test_copy_and_readonly_modes\n'
}

test_symlink_to_copy_preserves_host_perms() {
    tmpdir="$(mktemp -d)"
    host="$tmpdir/host-gemini"
    home="$tmpdir/home"
    populate_host "$host"
    chmod 0644 "$host/GEMINI.md"
    chmod 0755 "$host/config/rules"
    chmod 0644 "$host/config/rules/r1.md"

    write_env "$tmpdir/env" "$home" "symlink"
    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"

    # Switch to readonly; host file must remain 0644 (not have write bits stripped)
    write_env "$tmpdir/env" "$home" "readonly"
    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"

    [ ! -L "$home/.gemini/GEMINI.md" ] || fail "GEMINI.md should no longer be a symlink"
    python3 -c 'import os, stat, sys; mode = os.stat(sys.argv[1]).st_mode; assert (mode & stat.S_IWUSR), oct(mode)' "$host/GEMINI.md"

    # Switch from readonly symlink replacement if host had 0444? No, ensure host still has u+w
    # Also test switching from symlink -> copy when host file is 0444 (copy must not chmod host u+w)
    chmod 0444 "$host/GEMINI.md"
    write_env "$tmpdir/env" "$home" "symlink"
    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"
    write_env "$tmpdir/env" "$home" "copy"
    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"
    python3 -c 'import os, stat, sys; mode = os.stat(sys.argv[1]).st_mode; assert not (mode & stat.S_IWUSR), oct(mode)' "$host/GEMINI.md"

    cleanup_dir "$tmpdir"
    printf 'PASS: test_symlink_to_copy_preserves_host_perms\n'
}

test_partial_host_and_selective_flags() {
    tmpdir="$(mktemp -d)"
    host="$tmpdir/host-gemini"
    home="$tmpdir/home"
    mkdir -p "$host/config/skills/s1" "$host/antigravity-cli"
    printf '# Partial\n' > "$host/GEMINI.md"
    printf 'skill\n' > "$host/config/skills/s1/SKILL.md"
    printf '{"userSettings":{}}\n' > "$host/config/config.json"
    printf '{"allow":[]}\n' > "$host/antigravity-cli/settings.json"
    write_env "$tmpdir/env" "$home" "symlink" "true" "false" "false" "true"

    ANTIGRAVITY_ENV_FILE="$tmpdir/env" HOST_GEMINI_DIR="$host" sh "$SYNC_SCRIPT"

    [ -L "$home/.gemini/GEMINI.md" ] || fail "GEMINI.md should be synced"
    [ ! -e "$home/.gemini/config/skills" ] || fail "skills should be skipped when SYNC_SKILLS=false"
    [ ! -e "$home/.gemini/config/config.json" ] || fail "config/config.json should be skipped when SYNC_SETTINGS=false"
    [ ! -e "$home/.gemini/antigravity-cli/settings.json" ] || fail "settings.json should be skipped when SYNC_SETTINGS=false"
    [ ! -d "$host/.backups" ] || fail "backups should be skipped when SYNC_SETTINGS=false"
    [ ! -L "$home/.gemini/antigravity/global_workflows" ] || fail "absent host path should not create dangling symlink"

    cleanup_dir "$tmpdir"
    printf 'PASS: test_partial_host_and_selective_flags\n'
}

test_manifest_and_install
test_executable_scripts
test_missing_host_mount
test_empty_host_mount_warns_and_exits_zero
test_symlink_mode_and_writeback
test_idempotent_rerun
test_preexisting_local_backup
test_rolling_backups
test_backup_pruning_spaces_and_nontimestamp
test_nonwritable_host_backup_nonfatal
test_copy_and_readonly_modes
test_symlink_to_copy_preserves_host_perms
test_partial_host_and_selective_flags
