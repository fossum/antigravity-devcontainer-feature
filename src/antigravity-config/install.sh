#!/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
PREFIX="${PREFIX:-}"

TARGET_USER="${_REMOTE_USER:-root}"
TARGET_HOME="${_REMOTE_USER_HOME:-/root}"

SYNC_MODE="${SYNCMODE:-symlink}"
SYNC_RULES="${SYNCRULES:-true}"
SYNC_SKILLS="${SYNCSKILLS:-true}"
SYNC_SETTINGS="${SYNCSETTINGS:-true}"
BACKUP_ON_START="${BACKUPONSTART:-true}"

mkdir -p "$PREFIX/usr/local/etc" "$PREFIX/usr/local/bin"

cat > "$PREFIX/usr/local/etc/antigravity-sync.env" <<EOF
TARGET_USER="$TARGET_USER"
TARGET_HOME="$TARGET_HOME"
SYNC_MODE="$SYNC_MODE"
SYNC_RULES="$SYNC_RULES"
SYNC_SKILLS="$SYNC_SKILLS"
SYNC_SETTINGS="$SYNC_SETTINGS"
BACKUP_ON_START="$BACKUP_ON_START"
EOF

cp "$SCRIPT_DIR/sync-config.sh" "$PREFIX/usr/local/bin/antigravity-sync-config"
chmod 0755 "$PREFIX/usr/local/bin/antigravity-sync-config"
