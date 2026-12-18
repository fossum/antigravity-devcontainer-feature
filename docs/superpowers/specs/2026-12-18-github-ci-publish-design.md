# GitHub CI Build & Publish Design

**Date:** 2026-12-18  
**Status:** Approved

## Intent
Automate testing and publishing of the `antigravity-config` Dev Container Feature to GitHub Container Registry (GHCR) so any project can reference `ghcr.io/fossum/antigravity-devcontainer-feature/antigravity-config:1` in `devcontainer.json`.

## Approach
Use the official `devcontainers/action@v1` GitHub Action rather than custom `oras` scripts or manual tag-only releases.

## Design
- **Workflow:** `.github/workflows/release.yml`
  - `test` job (on `pull_request`, `push` to `main`, and `workflow_dispatch`): runs `sh test/antigravity-config/test.sh` on `ubuntu-latest`.
  - `publish` job (`needs: test`, on `push` to `main` or `workflow_dispatch`): uses `devcontainers/action@v1` with `publish-features: "true"`, `base-path-to-features: "./src"`, and `GITHUB_TOKEN` (`permissions: contents: read, packages: write`) to publish `ghcr.io/fossum/antigravity-devcontainer-feature/antigravity-config`.
- **Docs:** Update `README.md` with the exact `ghcr.io/fossum/antigravity-devcontainer-feature/antigravity-config:1` reference and note on GHCR package visibility.
