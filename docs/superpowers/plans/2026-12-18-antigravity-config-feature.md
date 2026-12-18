# Antigravity Dev Container Feature Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a reusable VS Code Dev Container Feature (`antigravity-config`) that shares Antigravity global rules, global skills/workflows, and CLI auto-approve settings between the host `~/.gemini` directory and the dev container with two-way write-back and safety contingencies.

**Architecture:** `devcontainer-feature.json` bind-mounts `${localEnv:HOME}${localEnv:USERPROFILE}/.gemini` to a fixed staging path `/mnt/host-gemini`. At image build time, `install.sh` records `$_REMOTE_USER`, `$_REMOTE_USER_HOME`, and feature options into `/usr/local/etc/antigravity-sync.env` and installs `/usr/local/bin/antigravity-sync-config`; at every container start (`postStartCommand`), `sync-config.sh` creates rolling backups of host `settings.json` and links or copies only the enabled config paths into `$TARGET_HOME/.gemini/`.

**Tech Stack:** Dev Container Features specification (`devcontainer-feature.json`), POSIX `sh` + standard coreutils (`cp`, `ln`, `mkdir`, `rm`, `ls`, `date`, `chmod`, `chown`).

**Spec:** [2026-12-18-antigravity-devcontainer-feature-design.md](file:///home/antigravity/docs/superpowers/specs/2026-12-18-antigravity-devcontainer-feature-design.md)

## Global Constraints

- POSIX `sh` and standard coreutils only in `install.sh` and `sync-config.sh` (no `jq`, `python3`, or `bash`-only syntax).
- Mount target in `devcontainer-feature.json` must be `/mnt/host-gemini` using `${localEnv:HOME}${localEnv:USERPROFILE}/.gemini`.
- Non-synced directories/files in `$TARGET_HOME/.gemini/` (caches, sessions, `mcp_config.json`, `hooks.json`) must remain container-local.
- Never alter ownership (`chown`) of `/mnt/host-gemini` on the host mount; only set ownership on container-side `$TARGET_HOME/.gemini` paths when running as root.
- Missing `/mnt/host-gemini` or missing sub-paths must warn/skip and exit `0` (never fail container startup).

## Review Focus

1. **Missing or empty `/mnt/host-gemini` mount:** Must log a warning and exit `0` without creating dangling symlinks or failing `postStartCommand`.
2. **Pre-existing non-symlink target in `$TARGET_HOME/.gemini/`:** Must be preserved by moving to `<target>.local.bak` before creating a symlink in `symlink` mode.
3. **Idempotent re-runs on container restart:** Re-running `antigravity-sync-config` when symlinks already point to `/mnt/host-gemini/...` must succeed cleanly without creating `.local.bak` backups of the symlinks.
4. **Rolling backup pruning:** When `/mnt/host-gemini/.backups/` has more than 5 `settings.json.*` snapshots, only the 5 newest are kept.
5. **Partial host setup:** If only some host paths exist (e.g. `GEMINI.md` exists, `antigravity/global_workflows/` does not), existing ones sync and absent ones are skipped without broken symlinks.

---

### Task 1: Feature Manifest and Build-Time Installer

**Files:**
- Create: `src/antigravity-config/devcontainer-feature.json`
- Create: `src/antigravity-config/install.sh`
- Create: `test/antigravity-config/test.sh`

**Interfaces:**
- Produces:
  - `src/antigravity-config/devcontainer-feature.json` with options `syncMode`, `syncRules`, `syncSkills`, `syncSettings`, `backupOnStart`, mount `/mnt/host-gemini`, and `postStartCommand: "/usr/local/bin/antigravity-sync-config"`.
  - `/usr/local/etc/antigravity-sync.env` exporting `TARGET_USER`, `TARGET_HOME`, `SYNC_MODE`, `SYNC_RULES`, `SYNC_SKILLS`, `SYNC_SETTINGS`, `BACKUP_ON_START`.
  - `/usr/local/bin/antigravity-sync-config` (executable copy of `sync-config.sh`).

- [ ] **Step 1: Write the failing test for manifest validation and `install.sh`**

Create `test/antigravity-config/test.sh` with a `test_manifest_and_install` function that:
- Checks `src/antigravity-config/devcontainer-feature.json` parses as valid JSON (via `jq` or `python3` in test harness only, or `node -e`) and has `id == "antigravity-config"`, `postStartCommand == "/usr/local/bin/antigravity-sync-config"`, `mounts[0].target == "/mnt/host-gemini"`, and all 5 options (`syncMode`, `syncRules`, `syncSkills`, `syncSettings`, `backupOnStart`).
- Runs `src/antigravity-config/install.sh` in a temp root prefix (`PREFIX=/tmp/...`, `_REMOTE_USER=vscode`, `_REMOTE_USER_HOME=/tmp/.../home/vscode`, `SYNCMODE=symlink`, `SYNCRULES=true`, `SYNCSKILLS=true`, `SYNCSETTINGS=true`, `BACKUPONSTART=true`) and asserts `$PREFIX/usr/local/bin/antigravity-sync-config` is executable and `$PREFIX/usr/local/etc/antigravity-sync.env` contains `TARGET_USER="vscode"` and `SYNC_MODE="symlink"`.

- [ ] **Step 2: Run test to verify it fails**

Run: `sh test/antigravity-config/test.sh`
Expected: FAIL because `devcontainer-feature.json` and `install.sh` do not exist yet.

- [ ] **Step 3: Create `src/antigravity-config/devcontainer-feature.json`**

Write the Feature metadata with:
- `id`: `"antigravity-config"`, `version`: `"1.0.0"`, `name`: `"Antigravity Config"`, `description`
- `options`: `syncMode` (`enum: ["symlink", "copy", "readonly"]`, default `"symlink"`), `syncRules` (boolean, default `true`), `syncSkills` (boolean, default `true`), `syncSettings` (boolean, default `true`), `backupOnStart` (boolean, default `true`)
- `mounts`: `[{ "source": "${localEnv:HOME}${localEnv:USERPROFILE}/.gemini", "target": "/mnt/host-gemini", "type": "bind" }]`
- `postStartCommand`: `"/usr/local/bin/antigravity-sync-config"`

- [ ] **Step 4: Create `src/antigravity-config/install.sh` (and placeholder `sync-config.sh`)**

Implement `install.sh` in POSIX `sh` (`set -eu`):
- Support `PREFIX="${PREFIX:-}"` for testability (default empty for real container builds).
- Resolve `TARGET_USER="${_REMOTE_USER:-root}"` and `TARGET_HOME="${_REMOTE_USER_HOME:-/root}"`.
- Read devcontainer-normalized option env vars (`SYNCMODE`, `SYNCRULES`, `SYNCSKILLS`, `SYNCSETTINGS`, `BACKUPONSTART`) with spec defaults.
- Write `$PREFIX/usr/local/etc/antigravity-sync.env` and install `sync-config.sh` to `$PREFIX/usr/local/bin/antigravity-sync-config` with mode `0755`.

- [ ] **Step 5: Run test to verify it passes**

Run: `sh test/antigravity-config/test.sh`
Expected: PASS for `test_manifest_and_install`.

- [ ] **Step 6: Commit**

```bash
git init && git add src/antigravity-config/ test/antigravity-config/test.sh
git commit -m "feat: add antigravity-config feature manifest and installer"
```

---

### Task 2: Runtime Sync Script (`sync-config.sh`) & Contingencies

**Files:**
- Modify: `src/antigravity-config/sync-config.sh`
- Modify: `test/antigravity-config/test.sh`

**Interfaces:**
- Consumes: `/usr/local/etc/antigravity-sync.env` (overrideable via `ANTIGRAVITY_ENV_FILE` and `HOST_GEMINI_DIR` for testing).
- Produces: Synced paths under `$TARGET_HOME/.gemini/`:
  - Rules (`SYNC_RULES=true`): `GEMINI.md`, `config/rules`
  - Skills (`SYNC_SKILLS=true`): `config/skills`, `antigravity/skills`, `antigravity/global_workflows`
  - Settings (`SYNC_SETTINGS=true`): `antigravity-cli/settings.json`

- [ ] **Step 1: Write failing tests for all sync modes and Review Focus cases**

Add tests to `test/antigravity-config/test.sh`:
1. `test_missing_host_mount`: `HOST_GEMINI_DIR` does not exist -> exits `0`, prints warning, creates no broken symlinks.
2. `test_symlink_mode_and_writeback`: Populates host `GEMINI.md`, `config/rules/r1.md`, `config/skills/s1/SKILL.md`, `antigravity/skills/s2/SKILL.md`, `antigravity/global_workflows/w1.md`, `antigravity-cli/settings.json`, plus non-synced `config/mcp_config.json` and `cache/tmp`. Asserts enabled items are symlinks into `$HOST_GEMINI_DIR`, writing via container symlink updates host file, and `mcp_config.json`/`cache` are NOT linked.
3. `test_idempotent_rerun`: Runs `sync-config.sh` twice in `symlink` mode -> exits `0`, no `.local.bak` created for symlinks.
4. `test_preexisting_local_backup`: Places a regular file at `$TARGET_HOME/.gemini/GEMINI.md` before running `symlink` mode -> moves it to `GEMINI.md.local.bak` and creates the symlink.
5. `test_rolling_backups`: Runs `symlink` mode with `BACKUP_ON_START=true` 7 times (with distinct timestamps or pre-seeded `.backups/settings.json.*` files) -> asserts at most 5 backup files remain in `$HOST_GEMINI_DIR/.backups/`.
6. `test_copy_and_readonly_modes`: Tests `SYNC_MODE=copy` (regular files, writable, edits do not mutate host) and `SYNC_MODE=readonly` (regular files, not writable).
7. `test_partial_host_and_selective_flags`: Host only has `GEMINI.md`; `SYNC_SKILLS=false` -> `GEMINI.md` links, absent/disabled paths are skipped cleanly.

- [ ] **Step 2: Run tests to verify they fail**

Run: `sh test/antigravity-config/test.sh`
Expected: FAIL on the new runtime sync tests.

- [ ] **Step 3: Implement `src/antigravity-config/sync-config.sh`**

Implement in POSIX `sh` (`set -eu`):
- Source `${ANTIGRAVITY_ENV_FILE:-/usr/local/etc/antigravity-sync.env}`.
- Use `HOST_DIR="${HOST_GEMINI_DIR:-/mnt/host-gemini}"` and `DEST_DIR="$TARGET_HOME/.gemini"`.
- If `[ ! -d "$HOST_DIR" ]` or `[ ! -r "$HOST_DIR" ]`, print warning to stderr and `exit 0`.
- Backup contingency: if `SYNC_MODE = "symlink"`, `BACKUP_ON_START = "true"`, and `[ -f "$HOST_DIR/antigravity-cli/settings.json" ]`, copy to `$HOST_DIR/.backups/settings.json.$(date +%Y%m%d%H%M%S)` and prune older `settings.json.*` files keeping newest 5.
- Helper `sync_item <rel_path>`:
  - Skip if source `$HOST_DIR/$rel_path` does not exist.
  - Ensure parent directory under `$DEST_DIR` exists.
  - Handle `symlink` (if target exists and `[ ! -L "$dst" ]`, `mv "$dst" "${dst}.local.bak"`; then `ln -sfn "$src" "$dst"`), `copy` (`rm -rf "$dst" && cp -a "$src" "$dst"`), and `readonly` (`rm -rf "$dst" && cp -a "$src" "$dst" && chmod -R a-w "$dst"`).
- If `id -u` is `0` and `$TARGET_USER` != `root`, `chown -R "$TARGET_USER"` on `$DEST_DIR` (never on `$HOST_DIR`).

- [ ] **Step 4: Run tests to verify they pass**

Run: `sh test/antigravity-config/test.sh`
Expected: All 8 tests PASS.

- [ ] **Step 5: Commit**

```bash
git add src/antigravity-config/sync-config.sh test/antigravity-config/test.sh
git commit -m "feat: implement runtime sync-config.sh with backup and mode contingencies"
```

---

### Task 3: Documentation & Final Verification

**Files:**
- Create: `README.md`

**Interfaces:**
- Consumes: `src/antigravity-config/devcontainer-feature.json` options and mount behavior.

- [ ] **Step 1: Write `README.md`**

Document:
- Usage snippet for `devcontainer.json` (both GHCR/published reference and local `.devcontainer/features/antigravity-config` reference).
- Options table (`syncMode`, `syncRules`, `syncSkills`, `syncSettings`, `backupOnStart`) with defaults and descriptions.
- What is synced vs intentionally kept local (`mcp_config.json`, `hooks.json`, caches, session state).
- Contingencies (`backupOnStart` rolling snapshots, `.local.bak` preservation, `copy`/`readonly` modes).
- Host `~/.gemini` prerequisite and optional `initializeCommand` snippet (`mkdir -p ~/.gemini` on macOS/Linux) for teams where new contributors haven't run Antigravity on the host yet.

- [ ] **Step 2: Run full test suite**

Run: `sh test/antigravity-config/test.sh`
Expected: Exit code `0`, all tests PASS.

- [ ] **Step 3: Commit**

```bash
git add README.md
git commit -m "docs: add README with usage, options, and host prerequisites"
```
