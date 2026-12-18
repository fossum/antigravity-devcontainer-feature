# Antigravity Dev Container Feature Design

**Date:** 2026-12-18  
**Topic:** VS Code Dev Container Feature to share Antigravity configurations between host and dev container  
**Status:** Draft (pending user approval)

---

## 1. Intent & Why

The user runs Antigravity (CLI and VS Code) on their local host machine and uses the Antigravity VS Code extension inside dev containers. Without sharing configuration, every new dev container requires manually re-creating global instructions, global skills/workflows, and auto-approve rules.

The goal is a reusable VS Code Dev Container Feature that automatically shares these configurations from the host into the container, with **two-way write-back** so new skills, rules, or auto-approves added inside a container persist on the host—while including built-in contingencies against accidental overwrites, concurrent-write clobbering, and missing host paths.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- Share **Global Instructions & Rules**: `~/.gemini/GEMINI.md` and `~/.gemini/config/rules/`
- Share **Global Skills & Workflows**: `~/.gemini/config/skills/`, plus `~/.gemini/antigravity/skills/` and `~/.gemini/antigravity/global_workflows/` when present on the host
- Share **Auto-Approves & CLI Settings**: `~/.gemini/antigravity-cli/settings.json`
- Support **two-way write-back** by default so changes made in the container reflect on the host immediately
- Provide **contingencies** for safety and isolation:
  - Automatic rolling backups of `settings.json` on container start
  - Configurable `syncMode` (`symlink` | `copy` | `readonly`) so any project can opt into isolation
  - Graceful handling when the host mount is absent or empty
- Work across different container `remoteUser` values (`vscode`, `node`, `root`, `ubuntu`, etc.) and host OSes (macOS, Linux, Windows).

### Non-Goals
- Sharing `mcp_config.json`, `hooks.json`, `plugins.json`, or `skills.json` (these frequently contain host-specific paths or local binaries that do not exist inside a Linux container).
- Sharing OS-specific VS Code `User/settings.json` or `globalStorage` (VS Code Settings Sync already handles editor settings).
- Sharing Antigravity CLI OAuth/keyring credentials (stored in the host OS keyring, not `~/.gemini/`).
- Creating `~/.gemini` on the host if it does not exist (Dev Container Features cannot run `initializeCommand` on the host; documented as a prerequisite).

### Anti-Goals
- **Full `~/.gemini` bind mount:** Mounting the entire `~/.gemini` directory directly into the container's home directory would mix runtime caches, session logs, and lock files across host and container, causing file-lock contention and cross-OS corruption.
- **Blocking container startup:** A missing host sub-file (e.g., no `global_workflows/` yet) or an unmounted staging directory (e.g., in GitHub Codespaces) must never crash `postStartCommand` or prevent the container from starting.

---

## 3. Constraints

1. **Static `mounts` in `devcontainer-feature.json`:** Feature `mounts` are evaluated before image build user variables (`$_REMOTE_USER_HOME`) exist, so the mount target must be a fixed staging path (e.g., `/mnt/host-gemini`), not `/home/vscode/.gemini`.
2. **Host OS path resolution:** `mounts` must use `${localEnv:HOME}${localEnv:USERPROFILE}/.gemini` so it resolves on macOS/Linux (`HOME`) and Windows (`USERPROFILE`).
3. **Docker bind-mount prerequisite:** Docker fails to start a container if a bind-mount source path does not exist on the host. Because Dev Container Features ignore `initializeCommand`, the README must note that `~/.gemini` must already exist on the host (which is true for any host with Antigravity installed).
4. **No `jq` / `python3` guaranteed in base images:** The feature's `install.sh` and runtime sync script must rely only on POSIX shell (`sh`) and standard coreutils (`cp`, `ln`, `mkdir`, `rm`, `ls`, `date`) so it works on Alpine, Debian, Ubuntu, and minimal images without extra dependencies.

---

## 4. Approaches Considered

### Approach A: Staged Host Mount + Selective Symlinks (Chosen)
Bind-mounts host `~/.gemini` to `/mnt/host-gemini`, then links only the selected config files/directories into `$_REMOTE_USER_HOME/.gemini/` at container start. Session state, caches, and locks stay local to the container.
- **Pros:** Instant two-way write-back; minimal moving parts; no external runtime dependencies; easy to toggle to `copy` or `readonly` per project.
- **Cons:** If host and container write to `settings.json` at the exact same moment, it is last-writer-wins. Mitigated by rolling startup backups.

### Approach B: Hybrid (Symlink Rules/Skills + JSON-Merge Write-Back for `settings.json`)
Symlinks markdown/skill directories live, but copies `settings.json` and uses a manual/hooked `agy-sync-back` script to JSON-merge rules back to the host.
- **Pros:** Prevents concurrent-write clobbering on `settings.json`.
- **Cons:** Requires `jq`/Python or custom JSON parser; write-back is deferred and relies on remembering a command or fragile container-exit hooks.

### Approach C: Full `~/.gemini` Direct Bind Mount (Rejected)
Mounts host `~/.gemini` directly to `/home/<user>/.gemini`.
- **Rejected because:** Breaks when `remoteUser` is not hardcoded, shares lock/cache/session files across host and container, and offers no selective-sync or isolation contingency.

---

## 5. Architecture & Design Decisions

*(Decisions marked `[Proposed]` were filled in as sensible defaults for user review.)*

### 5.1 Repository / Feature Layout `[Proposed]`
Structured as a standard, standalone Dev Container Feature repository so it can be used either locally (`.devcontainer/features/antigravity-config`) or published to GHCR:
```text
├── src/
│   └── antigravity-config/
│       ├── devcontainer-feature.json
│       ├── install.sh
│       └── sync-config.sh
├── test/
│   └── antigravity-config/
│       └── test.sh
└── README.md
```

### 5.2 Feature Metadata & Options (`devcontainer-feature.json`)
- **ID:** `antigravity-config`
- **Mount:**
  ```json
  "mounts": [
    {
      "source": "${localEnv:HOME}${localEnv:USERPROFILE}/.gemini",
      "target": "/mnt/host-gemini",
      "type": "bind"
    }
  ]
  ```
- **Lifecycle Hook:** `"postStartCommand": "/usr/local/bin/antigravity-sync-config"` (runs on every container start so newly added host files or recreated containers stay wired up).
- **Options `[Proposed]`:**
  - `syncMode` (string enum: `"symlink"` | `"copy"` | `"readonly"`, default `"symlink"`):
    - `symlink`: Symlinks selected items from `$_REMOTE_USER_HOME/.gemini/...` to `/mnt/host-gemini/...` (live two-way write-back).
    - `copy`: Copies selected items from `/mnt/host-gemini/...` into `$_REMOTE_USER_HOME/.gemini/...` on start (no write-back).
    - `readonly`: Copies selected items into `$_REMOTE_USER_HOME/.gemini/...` and removes write permissions (`chmod -R a-w`) on those copied config targets to prevent accidental container edits.
  - `syncRules` (boolean, default `true`): Sync `GEMINI.md` and `config/rules/`.
  - `syncSkills` (boolean, default `true`): Sync `config/skills/`, `antigravity/skills/`, and `antigravity/global_workflows/`.
  - `syncSettings` (boolean, default `true`): Sync `antigravity-cli/settings.json`.
  - `backupOnStart` (boolean, default `true`): In `symlink` mode, snapshots host `antigravity-cli/settings.json` before linking.

### 5.3 Build-Time Setup (`install.sh`)
- Runs as `root` during image build.
- Installs `sync-config.sh` to `/usr/local/bin/antigravity-sync-config` (`chmod +x`).
- Writes resolved feature options and `TARGET_USER="$_REMOTE_USER"`, `TARGET_HOME="$_REMOTE_USER_HOME"` into `/usr/local/etc/antigravity-sync.env` so `postStartCommand` knows the exact user and home directory regardless of base image.

### 5.4 Runtime Sync & Contingencies (`sync-config.sh`)
Runs at `postStartCommand`:
1. **Missing mount check:** If `/mnt/host-gemini` does not exist or is unreadable, log a warning and `exit 0`.
2. **Rolling backup contingency:** If `backupOnStart=true`, `syncMode=symlink`, and `/mnt/host-gemini/antigravity-cli/settings.json` exists, copy it to `/mnt/host-gemini/.backups/settings.json.<timestamp>` and prune older backups beyond the most recent 5.
3. **Directory/file mapping:** For each enabled item:
   - Ensure parent directory exists under `$TARGET_HOME/.gemini/`.
   - If the source path does not exist on `/mnt/host-gemini`, skip it gracefully (do not create dangling symlinks).
   - If the target path in `$TARGET_HOME/.gemini/` is already a regular file/directory (not a symlink) and we are switching to `symlink` mode, move it to `<target>.local.bak` rather than silently deleting it.
   - Apply `ln -sfn` (`symlink` mode), `cp -a` (`copy` mode), or `cp -a` + `chmod -R a-w` (`readonly` mode).
4. **Ownership:** Ensure newly created `$TARGET_HOME/.gemini` directories and local backups are owned by `$TARGET_USER` (not `root`), while leaving `/mnt/host-gemini` ownership untouched so host permissions aren't altered on Linux.

---

## 6. Left to the Builder

- Exact POSIX shell implementation of `install.sh` and `sync-config.sh` (ensuring compatibility with `dash`/`ash`/`bash`).
- Dev Container CLI test suite (`test/antigravity-config/test.sh` and `scenarios.json`) simulating a mounted `/mnt/host-gemini` directory across `symlink`, `copy`, and `readonly` modes.
- `README.md` documenting usage, options, the host `~/.gemini` existence requirement, and optional `initializeCommand` snippet for teams.
