# Editor versioning strategy

The data repo's CI uses pre-compiled editor CLI binaries for validation and version bumping. Binaries are published as GitHub Releases with mutable major-version tags.

## Binary release model

The editor publishes `audiflow-editor` binaries via GitHub Releases using two tag types:

| Tag | Type | Example | Purpose |
|-----|------|---------|---------|
| `v8.0.0` | immutable | specific release | Reproducibility, changelogs |
| `v8` | mutable | always points to latest v8.x | CI consumption |

This follows the same convention as GitHub Actions (e.g., `actions/checkout@v4`).

### Editor release workflow

`release.yml` runs on every push to the editor's `main`:

1. Read the version from the workspace `Cargo.toml` (e.g. `8.0.0`) and publish the crates to crates.io (an already-published version is skipped)
2. `cargo build --release` produces `audiflow-editor-{target}` for linux (x86_64, aarch64), macOS (x86_64, aarch64), and Windows (x86_64)
3. Create the GitHub Release for the immutable tag (`v8.0.0`) with the binaries attached, unless it already exists
4. Delete and recreate the mutable `v8` release and tag at the new commit with the latest binaries

### Data repo CI consumption

The data repo's workflows download the editor binary keyed by the schema major
read from `presets/meta.json:.schemaVersion`:

```yaml
- run: |
    major="$(jq -r .schemaVersion presets/meta.json)"
    gh release download "v${major}" \
      --repo audiflow/audiflow-preset-editor \
      --pattern 'audiflow-editor-x86_64-unknown-linux-gnu' \
      --output audiflow-editor
    chmod +x audiflow-editor
- run: ./audiflow-editor validate presets/
- run: ./audiflow-editor bump-versions HEAD~1
```

No Rust toolchain, no clone, no `cargo build` required. Branch name is not used.

## Version branch model

Releases are cut only from the editor's `main`. `release.yml` also fast-forwards a `v{N}` branch to `main`, where `N` comes from the `$id` of `crates/preset_core/assets/playlist-definition.schema.json`, but only if that branch exists and has not diverged; otherwise the step is skipped. Pushes to a `v{N}` branch do not trigger a release.

## What lives on version branches

- `crates/preset_core/assets/*.schema.json` -- schema definitions (SSoT)
- `crates/preset_core/` -- Rust models matching the schema
- `crates/preset_cli/` -- CLI tools (validate, bump_versions)
- `packages/preset_react/` -- Zod schemas for the editor UI
