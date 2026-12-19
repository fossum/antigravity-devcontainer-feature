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

if [ ! -d "$HOST_DIR" ] || [ ! -r "$HOST_DIR" ] || [ ! -x "$HOST_DIR" ]; then
    printf 'antigravity-config: host directory %s not found or unreadable; skipping sync.\n' "$HOST_DIR" >&2
    exit 0
fi

host_has_entries=0
for entry in "$HOST_DIR"/* "$HOST_DIR"/.[!.]* "$HOST_DIR"/..?*; do
    if [ -e "$entry" ] || [ -L "$entry" ]; then
        host_has_entries=1
        break
    fi
done

if [ "$host_has_entries" -eq 0 ]; then
    printf 'antigravity-config: host directory %s is empty; skipping sync.\n' "$HOST_DIR" >&2
    exit 0
fi

backup_file() {
    rel="$1"
    prefix="$2"
    src_file="$HOST_DIR/$rel"
    [ -f "$src_file" ] || return 0

    backup_dir="$HOST_DIR/.backups"
    ts="$(date +%Y%m%d%H%M%S)"
    if ! mkdir -p "$backup_dir" 2>/dev/null || ! cp "$src_file" "$backup_dir/$prefix.$ts" 2>/dev/null; then
        printf 'antigravity-config: warning: unable to write backup for %s to %s; continuing sync.\n' "$rel" "$backup_dir" >&2
        return 0
    fi

    LC_ALL=C
    export LC_ALL
    set -- "$backup_dir"/"$prefix".[0-9]*
    if [ -e "$1" ]; then
        total=$#
        if [ "$total" -gt 5 ]; then
            remove_count=$((total - 5))
            i=0
            for f in "$@"; do
                i=$((i + 1))
                if [ "$i" -le "$remove_count" ]; then
                    rm -f "$f" 2>/dev/null || true
                fi
            done
        fi
    fi
}

backup_settings() {
    backup_file "config/config.json" "config.json"
    backup_file "antigravity-cli/settings.json" "settings.json"
}

remove_existing_dst() {
    dst_path="$1"
    if [ -L "$dst_path" ]; then
        rm -f "$dst_path"
    elif [ -e "$dst_path" ]; then
        chmod -R u+w "$dst_path" 2>/dev/null || true
        rm -rf "$dst_path"
    fi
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
            remove_existing_dst "$dst"
            cp -a "$src" "$dst"
            ;;
        readonly)
            remove_existing_dst "$dst"
            cp -aL "$src" "$dst"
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
    sync_item "config/config.json"
    sync_item "antigravity-cli/settings.json"
fi

if [ "$(id -u)" -eq 0 ] && [ "$TARGET_USER" != "root" ]; then
    chown -R "$TARGET_USER" "$DEST_DIR"
fi
