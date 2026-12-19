# Antigravity Config Dev Container Feature

Shares your host Antigravity global instructions, rules, skills/workflows, and auto-approve settings with VS Code Dev Containers—supporting live two-way write-back by default, with built-in backup and isolation contingencies.

## Usage

### From a local feature folder

Copy `src/antigravity-config/` into `.devcontainer/features/antigravity-config/` and reference it in `.devcontainer/devcontainer.json`:

```json
{
  "features": {
    "./features/antigravity-config": {}
  }
}
```

### Published via GHCR (OCI registry)

```json
{
  "features": {
    "ghcr.io/fossum/antigravity-devcontainer-feature/antigravity-config:1": {
      "syncMode": "symlink",
      "backupOnStart": true
    }
  }
}
```

> **Note:** After the first publish workflow runs on `main`, ensure the `antigravity-config` package visibility in GitHub Packages (GHCR) is set to **Public** if you want to pull it without `docker login ghcr.io`.

## Options

| Option | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `syncMode` | `"symlink" \| "copy" \| "readonly"` | `"symlink"` | `symlink`: live two-way write-back to host. `copy`: writable container-local copy. `readonly`: non-writable container-local copy (`chmod a-w`). |
| `syncRules` | `boolean` | `true` | Share `GEMINI.md` and `config/rules/`. |
| `syncSkills` | `boolean` | `true` | Share `config/skills/`, `antigravity/skills/`, and `antigravity/global_workflows/`. |
| `syncSettings` | `boolean` | `true` | Share `config/config.json` and `antigravity-cli/settings.json` (settings and auto-approve rules). |
| `backupOnStart` | `boolean` | `true` | In `symlink` mode, keep the last 5 snapshots of `config/config.json` and `antigravity-cli/settings.json` under `~/.gemini/.backups/` on container start. |

## What Is Synced vs. Kept Local

- **Synced (when enabled and present on host):**
  - `~/.gemini/GEMINI.md`
  - `~/.gemini/config/rules/`
  - `~/.gemini/config/skills/`
  - `~/.gemini/antigravity/skills/`
  - `~/.gemini/antigravity/global_workflows/`
  - `~/.gemini/config/config.json`
  - `~/.gemini/antigravity-cli/settings.json`
- **Kept local to the container:**
  - `mcp_config.json`, `hooks.json`, `plugins.json`, `skills.json` (often reference host-specific paths or binaries)
  - Runtime caches, session logs, and lock files

## Contingencies

- **Rolling backups:** Before linking in `symlink` mode, `antigravity-sync-config` snapshots `config/config.json` and `antigravity-cli/settings.json` to `~/.gemini/.backups/<file>.<timestamp>` and prunes older snapshots beyond the 5 most recent per file.
- **Pre-existing container files:** If a target file or directory already exists in the container (not a symlink) when switching to `symlink` mode, it is moved to `<target>.local.bak` instead of being overwritten.
- **Per-project isolation:** Set `"syncMode": "copy"` or `"syncMode": "readonly"` in `devcontainer.json` for untrusted or isolated projects.
- **Missing host mount:** If `/mnt/host-gemini` is unavailable or unreadable (for example, in GitHub Codespaces), startup logs a warning and exits `0` without failing container creation.

## Host Prerequisite (`~/.gemini`)

Docker fails to start a container if a bind-mount source directory does not exist on the host, and Dev Container Features cannot run `initializeCommand` on the host. Ensure `~/.gemini` already exists on your host machine (created automatically once you run Antigravity).

For teams where new contributors might not have run Antigravity on their host yet, add an `initializeCommand` in your project's `devcontainer.json`:

```json
{
  "initializeCommand": "mkdir -p ~/.gemini"
}
```
