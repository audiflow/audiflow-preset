# Multi-environment deployment

This repo serves prod and dev environments across multiple schema majors from a single GitHub Pages deployment. Each deploy is driven by a git tag; old majors stay published as long as their tags exist.

## Source model

Two long-lived branches: `main` (promoted/stable; `prod/v{M}.{m}` tags are cut here automatically) and `develop` (current-major integration branch; `dev/v{M}.{m}` tags are cut here automatically). The dev channel is read by the app's dev and stg flavors. Promotion is `develop` -> PR -> `main`. A `dev/v{M}.{m}` tag can also be pushed by hand on an unmerged PR branch commit to preview it on the dev channel; see [Dev channel](#dev-channel).

`presets/` and `schema/` live at the repo root. There is no per-env or per-version source directory.

## Tag convention

`{env}/v{schemaVersion}.{dataVersion}` where `env in {prod, dev}`.

- `schemaVersion` is read from `presets/meta.json` (sole SoT for schema major).
- `dataVersion` is read from `presets/meta.json`, bumped automatically by CI on every push.
- Never put a dev tag on a commit that was already deployed by any tag (a prod tag, or an earlier dev tag). `actions/deploy-pages` identifies a deployment by commit SHA, so a second deploy of the same SHA reports success while Pages keeps serving whatever was live.

## Deploy artifact layout

Each deploy uploads a Pages artifact with this tree (no persistent deploy branch):

```
_site/
  assets/v7/       <- highest-minor prod/v7.* tag
  assets/v8/       <- highest-minor prod/v8.* tag
  assets-dev/v7/   <- highest-minor dev/v7.* tag
  assets-dev/v8/   <- highest-minor dev/v8.* tag
```

## How it works

- Push to `main` or `develop` (touching `presets/**.json`) -> `bump-versions.yml` runs `audiflow-editor bump-versions`, commits, and tags `prod/v{schemaVersion}.{dataVersion}` (from `main`) or `dev/v{schemaVersion}.{dataVersion}` (from `develop`).
- That tag push -> `deploy-pages.yml` enumerates all matching tags, picks the highest minor per `(env, major)`, builds the deploy tree from the winning tags' `presets/` content into `_site/`, uploads it via `actions/upload-pages-artifact`, and publishes it via `actions/deploy-pages`. Each deploy fully replaces the live tree; directories without a backing tag (e.g. legacy `assets-stg/*`) simply do not appear in the new artifact.

## Dev channel

To preview a PR on the dev channel, tag its head commit and push the tag:

```bash
git tag dev/v8.13            # minor above every existing dev/v8.* tag
git push origin dev/v8.13
# After more commits on the same PR, move the tag:
git tag -f dev/v8.13 && git push -f origin dev/v8.13
```

The branch commit still carries main's `dataVersion`s, and the app skips a preset whose `dataVersion` equals its cached one. So when `build-pages-tree.sh` exports the dev winner, `bump-dev-tree.sh` sets every preset changed since the tag's merge-base with `main` to one past the highest version among the tag, `main`, and the live `assets-dev` site, and does the same for the root `meta.json`. Nothing is committed; the bump exists only in the deployed tree. Every deploy repeats it, so a prod deploy also advances the dev versions and dev apps refetch once.

A dev tag whose commit is already in `main` has no changes against its merge-base and deploys unchanged.

## Schema major lifecycle

1. Schema v7 is current: `presets/meta.json:.schemaVersion = 7`.
2. Schema v8 ships: once the editor `v8` release exists, bump `schemaVersion` to 8 on `feat/v8`, migrate all presets, and merge the PR into `main` (see docs/development/version-branch-rollout.md).
3. Bug fix for v7: check out an old `prod/v7.x` tag, branch off, fix, manually tag `prod/v7.{x+1}`, push the tag.
4. Both `/assets/v7/` and `/assets/v8/` are served concurrently.
5. Sunset v7: delete every `prod/v7.*` and `dev/v7.*` tag; next deploy run drops the directory.

## Branch + tag protection

- `main` and `develop` (ruleset `base-branches`): PR required with one approving code-owner review, required status check `cla / cla-check`, no force-push, no delete. `validate.yml` runs on PRs but is not a required check.
- Tags `prod/**`: never overwrite (`bump-and-tag.sh` skips a tag that already exists; no tag ruleset is configured). Tags `dev/**`: may be moved with `git tag -f` to update a dev preview.

## GitHub Pages configuration

Pages source is set to "GitHub Actions" (Settings > Pages > Build and deployment > Source). No persistent deploy branch exists; each successful `deploy-pages.yml` run publishes a fresh artifact via `actions/deploy-pages`.
