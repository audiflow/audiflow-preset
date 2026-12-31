# System Overview

## Goal

Serve as the source of truth for preset configurations consumed by the audiflow mobile app on the prod and dev channels (the app's dev and stg flavors both read the dev channel). This repository is a static data store with CI-driven validation and deployment -- it contains no application logic.

## Context

This repository is part of:
- The audiflow podcast ecosystem (3 repos: app, editor, config data)
- A data pipeline: Editor -> Git commit -> CI validation/bump -> GitHub Pages -> App fetch
- A schema contract: all JSON must conform to the schemas vendored under `schema/`
- A tag-driven deployment model: data lives on `main`; `{env}/v{schemaVersion}.{dataVersion}` tags select what is deployed

## High-level structure

The `main` branch holds everything:
- `.github/workflows/`: CI pipelines (validation, deployment, version bumping)
- `docs/`: Repository documentation
- `scripts/ci/`: Shell helpers used by the CI workflows (bump and tag, deploy target selection, Pages tree build)
- `tests/scripts/`: Bash test harness for `scripts/ci/`
- `presets/`: All configuration data
  - `meta.json`: Root index for preset discovery
  - `{presetId}/meta.json`: Per-preset feed matching and playlist ordering
  - `{presetId}/playlists/{playlistId}.json`: Individual playlist definitions
- `schema/`: Vendored JSON Schema files and validation tooling
  - `playlist-definition.schema.json`: Playlist definition schema
  - `preset-index.schema.json`: Root index schema
  - `preset-meta.schema.json`: PresetMeta schema
  - `VERSION`: Schema major used to pick the `audiflow-editor` release for local validation
  - `scripts/validate.sh`: Local validation using the `audiflow-editor` binary (downloaded via `gh`; it validates against its embedded schemas)

## Main data flow

1. User edits configs in `audiflow-preset-editor` (local-first)
2. User commits changes on a branch and opens a PR into `develop` (later promoted to `main` via PR)
3. On PR: CI downloads pre-compiled `audiflow-editor` binary, runs `validate` against `presets/`
4. On merge: CI runs `audiflow-editor bump-versions` to auto-increment `dataVersion` fields, commits, and tags `dev/v{schemaVersion}.{dataVersion}` (on `develop`) or `prod/v{schemaVersion}.{dataVersion}` (on `main`)
5. The tag push triggers `deploy-pages.yml`, which builds a Pages artifact from the highest-minor tag per `(env, major)` (e.g., `/assets/v8/`, `/assets-dev/v8/`) and deploys it
6. App fetches `meta.json` -> preset meta -> playlist definitions (lazy, cached)

## Primary interfaces

- **Input**: JSON files authored by the editor tool, merged into `develop` and then `main` via PR
- **Output**: Static files served at `https://audiflow.github.io/audiflow-preset/`
- **External dependencies**:
  - `audiflow-preset-editor` (pre-compiled `audiflow-editor` binary): validation and version bumping
  - GitHub Pages: static hosting
  - GitHub Actions: CI/CD

## Design constraints

- No application code in this repository -- data, schema, and infrastructure only
- All JSON must pass schema validation before merge
- `dataVersion` fields are managed by CI, not manually edited
- The `presets/` directory at each winning tag is the deployment root for that `(env, major)`
- Three schemas govern three file types: root index, preset meta, playlist definition
- Multiple schema versions can be served concurrently (e.g., `/assets/v7/` and `/assets/v8/`)
- `main` and `develop` are the long-lived branches; old majors are served from their existing tags

## When to update

Update when: new CI workflows are added, deployment target changes, new schema files are vendored, branch model changes, or the relationship with the editor repo changes.
