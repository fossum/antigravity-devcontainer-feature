#!/bin/sh
set -eu

ENV_FILE="${ANTIGRAVITY_ENV_FILE:-/usr/local/etc/antigravity-sync.env}"
if [ -f "$ENV_FILE" ]; then
    # shellcheck disable=SC1090
    . "$ENV_FILE"
fi

TARGET_USER="${TARGET_USER:-root}"
TARGET_HOME="${TARGET_HOME:-/root}"
SYNC_MODE="${SYNC_MODE:-symlink}"
SYNC_RULES="${SYNC_RULES:-true}"
SYNC_SKILLS="${SYNC_SKILLS:-true}"
SYNC_SETTINGS="${SYNC_SETTINGS:-true}"
BACKUP_ON_START="${BACKUP_ON_START:-true}"

HOST_DIR="${HOST_GEMINI_DIR:-/mnt/host-gemini}"
DEST_DIR="$TARGET_HOME/.gemini"

if [ ! -d "$HOST_DIR" ] || [ ! -r "$HOST_DIR" ]; then
    printf 'antigravity-config: host directory %s not found or unreadable; skipping sync.\n' "$HOST_DIR" >&2
    exit 0
fi

backup_settings() {
    src_settings="$HOST_DIR/antigravity-cli/settings.json"
    [ -f "$src_settings" ] || return 0

    backup_dir="$HOST_DIR/.backups"
    mkdir -p "$backup_dir"
    ts="$(date +%Y%m%d%H%M%S)"
    cp "$src_settings" "$backup_dir/settings.json.$ts"

    count=0
    for f in $(ls -1r "$backup_dir"/settings.json.* 2>/dev/null || true); do
        count=$((count + 1))
        if [ "$count" -gt 5 ]; then
            rm -f "$f"
        fi
    done
}

sync_item() {
    rel="$1"
    src="$HOST_DIR/$rel"
    dst="$DEST_DIR/$rel"

    [ -e "$src" ] || return 0

    mkdir -p "$(dirname -- "$dst")"

    case "$SYNC_MODE" in
        symlink)
            if [ -e "$dst" ] && [ ! -L "$dst" ]; then
                rm -rf "${dst}.local.bak"
                mv "$dst" "${dst}.local.bak"
            fi
            ln -sfn "$src" "$dst"
            ;;
        copy)
            if [ -e "$dst" ] || [ -L "$dst" ]; then
                chmod -R u+w "$dst" 2>/dev/null || true
                rm -rf "$dst"
            fi
            cp -a "$src" "$dst"
            ;;
        readonly)
            if [ -e "$dst" ] || [ -L "$dst" ]; then
                chmod -R u+w "$dst" 2>/dev/null || true
                rm -rf "$dst"
            fi
            cp -a "$src" "$dst"
            chmod -R a-w "$dst"
            ;;
        *)
            printf 'antigravity-config: unknown syncMode "%s"\n' "$SYNC_MODE" >&2
            exit 1
            ;;
    esac
}

mkdir -p "$DEST_DIR"

if [ "$SYNC_MODE" = "symlink" ] && [ "$BACKUP_ON_START" = "true" ] && [ "$SYNC_SETTINGS" = "true" ]; then
    backup_settings
fi

if [ "$SYNC_RULES" = "true" ]; then
    sync_item "GEMINI.md"
    sync_item "config/rules"
fi

if [ "$SYNC_SKILLS" = "true" ]; then
    sync_item "config/skills"
    sync_item "antigravity/skills"
    sync_item "antigravity/global_workflows"
fi

if [ "$SYNC_SETTINGS" = "true" ]; then
    sync_item "antigravity-cli/settings.json"
fi

if [ "$(id -u)" -eq 0 ] && [ "$TARGET_USER" != "root" ]; then
    chown -R "$TARGET_USER" "$DEST_DIR"
fi
