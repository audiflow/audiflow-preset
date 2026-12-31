# Change workflow

## Branches

- `develop` is the current-major integration branch (= dev channel); `main` is promoted/stable (= prod channel). Branch from `develop`, open a PR into `develop`, and promote with a PR from `develop` into `main`.
- Old majors are tag-only; see hotfix section below.

## Adding a new preset

1. Branch from `develop`: `git checkout develop && git pull && git checkout -b feat/<preset>`.
2. Create directory: `presets/{presetId}/`.
3. Create `presets/{presetId}/meta.json` (required: `dataVersion`, `id`, `feedUrls`, `playlists`).
4. Create `presets/{presetId}/playlists/{playlistId}.json` for each playlist.
5. Add a `PresetSummary` entry to `presets/meta.json:.presets` (matching `id`, `dataVersion`, `displayName`, `feedUrlHints`, `playlistCount`). List every URL from the preset's `feedUrls` in `feedUrlHints`; add exactly one entry per preset, even if it has several feed URLs.
6. Validate locally: `schema/scripts/validate.sh presets/**/*.json`.
7. Open a PR into `develop`. CI runs `validate.yml`; on merge, `bump-versions.yml` cuts a `dev/v{M}.{m}` tag and deploys to the dev channel. Promoting `develop` into `main` cuts a `prod/v{M}.{m}` tag.

## Modifying an existing preset on the current schema major

For old majors, follow the [hotfix steps](#hotfix-on-an-old-schema-major) instead: they bump `dataVersion` and push a tag by hand.

1. Branch from `develop`.
2. Edit JSON under `presets/{presetId}/`.
3. Do NOT manually bump `dataVersion` -- CI handles it.
4. Validate locally.
5. Open a PR into `develop`.
6. Optional: preview on the dev channel (dev/stg app flavors) by tagging the PR head `dev/v{M}.{n}`; see [Dev channel](../architecture/multi-env-deploy.md#dev-channel).

## Adding a playlist to an existing preset

1. Create `presets/{presetId}/playlists/{newPlaylistId}.json`.
2. Add `{newPlaylistId}` to `presets/{presetId}/meta.json:.playlists`.
3. Update `playlistCount` in `presets/meta.json` for that preset.
4. Validate locally.

## Hotfix on an old schema major

1. List tags for the target major: `git tag -l 'prod/v6.*'`.
2. Check out the latest one: `git checkout prod/v6.42`.
3. Branch: `git checkout -b hotfix/v6-fix-X`.
4. Apply fix; bump `dataVersion` manually (no CI on hotfix branches): `jq '.dataVersion += 1' presets/meta.json | sponge presets/meta.json` (and update affected per-preset `dataVersion`s if you touched them).
5. Commit; tag with the next free minor: `git tag prod/v6.43`.
6. Push the tag (not the branch): `git pull --tags && git push origin prod/v6.43`. Push fails if `prod/v6.43` already exists -- re-fetch and pick a higher minor.

## Schema major bump

See `docs/development/version-branch-rollout.md`.

## CI behavior

- **PR to `main` or `develop`** (`validate.yml`): downloads `audiflow-editor` matching `presets/meta.json:.schemaVersion` on the PR head, runs `validate`.
- **Push to `main` or `develop`** (`bump-versions.yml`): bumps `dataVersion`, commits, tags `prod/v{M}.{d}` (from `main`) or `dev/v{M}.{d}` (from `develop`), pushes tag.
- **Push of any `prod/v*.*` or `dev/v*.*` tag** (`deploy-pages.yml`): builds a Pages artifact from all matching tags (highest minor per env+major wins) and deploys it via GitHub Actions. The dev tree's changed presets get their `dataVersion`s raised during the build. No persistent deploy branch.
