---
name: audiflow-preset
description: Create and update audiflow presets and playlist definitions. Use this skill whenever the user wants to create a new preset, modify an existing preset or playlist, analyze a podcast RSS feed for grouping, search for podcast feeds, validate presets, or discuss any aspect of the audiflow playlist schema (grouping methods, title extractors, episode filters, static classifiers, numbering). Also trigger when the user mentions preset IDs, feed URLs, the audiflow-editor CLI, or refers to files under presets/. Even if the user just says "add a podcast" or "new preset" or names a specific podcast, this skill applies.
---

# audiflow-preset

Create and manage presets for the audiflow ecosystem. This skill covers the full workflow: searching for podcasts, analyzing RSS feeds, writing preset JSON (schema v8), and validating with the editor CLI.

## Quick Reference

### File structure
```
presets/
  meta.json                         # Root index (all presets)
  {presetId}/
    meta.json                       # Preset meta (feed matching, playlist order)
    DESIGN.md                       # Design rationale (optional but recommended)
    playlists/
      {playlistId}.json             # Playlist definition (grouping, display)
```

### Four grouping methods (`grouping.by`)
| Method | Groups by | Best for |
|--------|-----------|----------|
| `seasonNumber` | Season number (title or RSS) | Podcasts with S01E01 or bracket numbering |
| `year` | Publication year | Long-running podcasts, no clear title pattern |
| `titleDiscovery` | Auto-detected title patterns | Story arcs, recurring series |
| `titleClassifier` | Regex rules you define in `grouping.staticClassifiers` | Bracket prefixes, category markers, mixed formats |

### Selector (optional)
| `selector` | Behavior |
|------------|----------|
| _(absent)_ | One selector entry; all groups shown as cards inside it |
| `{ "partitionBy": "seasonNumber" }` | One selector entry per season, groups as cards within |
| `{ "partitionBy": "year" }` | One selector entry per year, groups as cards within |

For full schema details, read `references/schema-reference.md`. The v8 schema rejects unknown fields, so the legacy v4 fields (`resolverType`, `presentation`, `groups`, `groupList`, `episodeList`, top-level `titleExtractor`) fail validation.

---

## Workflow: Creating a New Preset

### Step 1: Find the podcast feed

If the user provides a feed URL, skip to Step 2. Otherwise, search by title:

```bash
python3 <skill_path>/scripts/search-feeds.py "podcast name" --country jp
```

The script uses the iTunes Search API. Adjust `--country` as needed (us, gb, etc.). Present results and let the user pick the right podcast. Note the `feedUrl` from the chosen result.

### Step 2: Analyze the feed

Prerequisite: requires Python 3.9+ and the `defusedxml` package (`pip install defusedxml`).

```bash
python3 <skill_path>/scripts/analyze-feed.py "<feed_url>"
```

This fetches the RSS feed and reports:
- Feed metadata (title, episode count, date range)
- The derived preset ID (printed as "Pattern ID")
- RSS season/episode tag coverage
- Title numbering patterns detected
- Bracket formats
- Recurring title prefixes
- Suggested grouping method (printed as "Resolver type"; use the value as `grouping.by`) with reasoning
- Suggested static classifiers (for titleClassifier) and episode filters, already in v8 shape
- Sample episode titles

Review the output carefully. The suggestions are starting points -- episode titles can be messy and the heuristics may miss nuances. Always look at the sample titles yourself and consider:
- Are there distinct series/formats that should be separate playlists?
- Which episodes should be filtered out (reruns, trailers, ads)?
- Do title patterns have enough consistency for regex extraction?

### Step 3: Derive the preset ID

The ID is deterministic (`preset_core` `services/preset_id.rs`):
```python
import hashlib
# Prefer podcastGuid when available; otherwise the first feed URL. Both are trimmed.
source = podcast_guid.strip() if podcast_guid and podcast_guid.strip() else feed_url.strip()
preset_id = hashlib.md5(source.encode()).hexdigest()[:12]
```

`analyze-feed.py` prints this value. `audiflow-editor validate` re-derives every 12-hex ID and fails if it does not match `podcastGuid` / `feedUrls`.

### Step 4: Design the preset

Before writing JSON, think through these decisions:

**How many playlists?** Look at the episode types. A podcast with regular episodes, bonus content, and live recordings might need 3 playlists. A simple seasonal podcast might need just 1.

**Episode ownership**: Playlists with `episodeFilters` claim episodes first; filter-less playlists get the remainder. Within each tier, lower `priority` claims first. The editor assigns `priority` from the order of the preset meta `playlists` array (0, 1, 2, ...); when writing files by hand, keep them in sync. Use this to separate distinct episode types.

**Grouping method per playlist**: Different playlists under the same preset can use different `grouping.by` values. The "regular series" playlist might use `seasonNumber` while the "extras" playlist uses `titleClassifier`.

**Grouping selection guide** -- choose based on the podcast's structure, not just what metadata exists:
- `seasonNumber`: Use when RSS season tags are reliable (high coverage) AND each season maps to a meaningful unit (a story arc, a topic, a guest run). Many seasons (10+) make this worthwhile. If the podcast only has 2-3 RSS seasons, this gives too few groups.
- `year`: Use for long-running podcasts (200+ episodes) where no clear title patterns exist. Also good as a secondary "alternative view" playlist alongside a primary grouping.
- `titleDiscovery`: Use when episodes have recurring title patterns that naturally form groups (professor names, series arcs, recurring segments) but there are too many groups to enumerate manually, or new groups appear regularly without preset changes.
- `titleClassifier`: Use when you need explicit control over grouping rules -- bracket prefixes, category markers, or mixed formats where regex rules define each group. Best when the number of groups is stable and manageable.

**Classifier design for titleClassifier**: Classifiers in `grouping.staticClassifiers` evaluate in order, first match wins. Put specific patterns first, catch-all (no `pattern`) last. Consider:
- Guest episodes (match guest name in title)
- Topic clusters (match recurring topic keywords)
- Format variants (daily, weekly, special editions)
- Catch-all bucket at the end

If the user already has a specific structure in mind, follow their design. The analysis from Step 2 is a suggestion, not a prescription.

### Step 5: Write the JSON files

Create three levels of files:

**1. Preset directory and meta**:
```
presets/{presetId}/meta.json
```
```json
{
  "dataVersion": 1,
  "id": "{presetId}",
  "podcastGuid": "guid-if-available",
  "feedUrls": ["https://..."],
  "yearGroupedEpisodes": false,
  "playlists": ["playlist_id_1", "playlist_id_2"]
}
```

Omit `podcastGuid` when the feed has none. Set `yearGroupedEpisodes: true` for podcasts with 200+ episodes where year grouping helps navigation in the main episode list. `showEpisodeThumbnail` (default `true`) hides row thumbnails in that list when `false`.

**2. Playlist definitions**:
```
presets/{presetId}/playlists/{playlistId}.json
```

Every playlist needs `id` (same as the file name), `displayName`, `priority`, and `grouping` with `by`. Refer to `references/schema-reference.md` for all field options. Here are templates for common setups:

**Understanding the two titleExtractors**: There are two different places titleExtractor appears, and they do completely different things:
- **`groupItem.titleExtractor`**: Generates **group titles** (the name of a season or year). It runs against a representative episode from each group. For a seasonNumber playlist, this produces the label for each season card -- e.g., "Lincoln Arc" or "Season 5". If the podcast doesn't have named series arcs, use `"source": "seasonNumber"` with a template like `"シーズン ${0}"` or `"Season ${0}"` to generate clean season labels.
- **`episodeItem.titleExtractor`**: Transforms **episode display names** within groups. It strips redundant info (like the series name) that's already conveyed by the group context. For example, stripping `【COTEN RADIO リンカン編15】` down to just the episode title.

Templates use `${0}` for the whole match (or the raw value when there is no `pattern`) and `${1}`, `${2}`, ... for capture groups. There is no `group` field and no `{value}` placeholder.

Do not confuse these. A pattern that extracts episode-level text (like `「(.+?)」`) belongs in `episodeItem.titleExtractor`, not `groupItem.titleExtractor`.

**seasonNumber** (most common for season-based podcasts):
```json
{
  "id": "seasons",
  "displayName": "Seasons",
  "priority": 0,
  "grouping": {
    "by": "seasonNumber"
  },
  "groupItem": {
    "showDateRange": true,
    "titleExtractor": {
      "source": "title",
      "pattern": "regex to extract the SERIES/SEASON NAME from a representative episode title",
      "template": "${1}",
      "fallback": {
        "source": "seasonNumber",
        "template": "Season ${0}"
      }
    }
  },
  "groupListing": {
    "sort": { "field": "playlistNumber", "order": "ascending" },
    "yearBinding": "pinToYear"
  },
  "episodeItem": {
    "titleExtractor": {
      "source": "title",
      "pattern": "regex to clean up EPISODE DISPLAY NAMES (strip redundant series prefix etc.)",
      "template": "${1}"
    }
  }
}
```

When season numbers are in the titles rather than RSS tags, add `grouping.numberingExtractor` (e.g. `{ "source": "title", "pattern": "【(\\d+)-(\\d+)】", "seasonGroup": 1, "episodeGroup": 2, "fallbackToRss": true }`).

**titleClassifier** (most common for category-based podcasts):
```json
{
  "id": "by_category",
  "displayName": "Categories",
  "priority": 0,
  "grouping": {
    "by": "titleClassifier",
    "staticClassifiers": [
      { "id": "series_a", "displayName": "Series A", "pattern": { "source": "title", "pattern": "regex" } },
      { "id": "series_b", "displayName": "Series B", "pattern": { "source": "title", "pattern": "regex" } },
      { "id": "other", "displayName": "Other" }
    ]
  }
}
```

**Catch-all playlist** (claims remaining episodes; give it the highest `priority` of the preset):
```json
{
  "id": "extras",
  "displayName": "Extras",
  "priority": 1,
  "grouping": {
    "by": "titleClassifier",
    "staticClassifiers": [
      { "id": "bonus", "displayName": "Bonus", "pattern": { "source": "title", "pattern": "bonus|extra" } },
      { "id": "other", "displayName": "Other" }
    ]
  },
  "groupListing": {
    "sort": { "field": "newestEpisodeDate", "order": "descending" }
  }
}
```

**3. Update the root index** (`presets/meta.json`):

Add an entry to the `presets` array:
```json
{
  "id": "{presetId}",
  "dataVersion": 1,
  "displayName": "Podcast Title",
  "feedUrlHints": ["https://anchor.fm/s/{id}/podcast/rss"],
  "playlistCount": 2
}
```

Add exactly one entry per preset. `feedUrlHints` lists every URL in the preset's `feedUrls`, in the same order (the editor writes it this way). The app treats the preset as a candidate if any hint is a substring of the podcast's feed URL. `audiflow-editor validate` fails if an `id` appears twice.

### Step 6: Write a DESIGN.md

Create `presets/{presetId}/DESIGN.md` documenting:
- Feed characteristics (title format variations, metadata gaps)
- Playlist breakdown (what each captures and why)
- Episode identification strategy (primary patterns, fallbacks)
- Grouping decisions (why this structure, catch-all strategy)

This helps future maintainers understand the reasoning behind regex choices.

### Step 7: Preview in browser

After writing the preset files, launch the editor web UI so the user can see the actual grouping result with live RSS data:

```bash
# Start the editor in the background (downloads binary automatically)
nohup ./editor.sh > /dev/null 2>&1 &
EDITOR_PID=$!
```

Tell the user: "Editor is running at http://localhost:8080 -- open it to preview your preset with live feed data. Let me know when you're done and I'll stop the server."

When the user is done previewing:
```bash
kill $EDITOR_PID 2>/dev/null
```

If the preview reveals issues (wrong grouping, mismatched regex, episodes in the wrong playlist), fix the JSON files and reload the browser -- the editor picks up file changes.

The preview step is optional but recommended for new presets. Skip it if the user just wants to validate and commit.

### Step 8: Validate

```bash
schema/scripts/validate.sh
```

With no arguments this validates all of `presets/` (pass files or directories to narrow it). It requires the `gh` CLI: it downloads the `audiflow-editor` release matching `schema/VERSION` and runs `audiflow-editor validate`. Fix any errors before committing.

---

## Workflow: Updating an Existing Preset

1. Read the existing preset files and DESIGN.md
2. Understand what needs to change (new playlist, updated classifiers, filter tweaks)
3. If modifying regex patterns, analyze sample titles first -- run `analyze-feed.py` to see current episode titles
4. Make changes, keeping the DESIGN.md in sync
5. Preview with `./editor.sh` to verify grouping looks correct in the browser (optional)
6. Validate with `schema/scripts/validate.sh`
7. Do not bump `dataVersion` by hand: on merge to `develop` or `main`, CI runs `audiflow-editor bump-versions` and tags the result (see `docs/architecture/multi-env-deploy.md`)

---

## Editor CLI Commands

The `audiflow-editor` binary is downloaded automatically by the scripts in `schema/scripts/` (`validate.sh`, `ensure-editor.sh`) and by `./editor.sh`.

| Command | Usage | Purpose |
|---------|-------|---------|
| `validate` | `audiflow-editor validate presets/` | Validates JSON against schemas, plus duplicate root index IDs, cross-preset `podcastGuid`/`feedUrls` conflicts, and preset ID derivation |
| `format` | `audiflow-editor format --check` | Normalizes JSON formatting (`--check` only reports) |
| `serve` | `audiflow-editor serve --data-dir .` | Starts the web editor on http://localhost:8080 (what `./editor.sh` runs) |
| `bump-versions` | `audiflow-editor bump-versions HEAD~1` | Increments `dataVersion` for changed presets (CI use) |

Schema version is tracked in `schema/VERSION` (currently 8). The binary is fetched with `gh release download v{VERSION}` from `audiflow/audiflow-preset-editor` and cached in `.cache/bin/v{VERSION}/`.

---

## Title Pattern Conventions

### Japanese podcasts

Common patterns to look for:
- Full-width brackets: `【content】` -- very common for categorization
- Numbered brackets: `【{season}-{episode}】` -- structured numbering
- Date brackets: `【{month}月{day}日】` -- daily/weekly shows
- Series markers: `{series}編`, `{topic}シリーズ`
- Special markers: `番外編`, `特別編`, `ゲスト回`
- Counter words: `第{n}回`, `第{n}話`

### English podcasts

- `S{n}E{n}` or `Season {n}, Episode {n}` -- standard season/episode
- `{Series Title} - {Episode}` or `{Series Title} | {Episode}` -- delimiter-based
- `Ep. {n}:`, `Episode {n}:`, `#{n}` -- episode numbering
- `Best of`, `Encore:`, `Replay:` -- rerun markers (often filtered out)
- `Bonus:`, `Extra:`, `Special:` -- special content markers

### Writing robust regex patterns

- Escape special regex characters in literal text
- Use `\\s*` or `\\s+` for flexible whitespace
- Use non-greedy quantifiers (`+?`, `*?`) to avoid over-matching
- For Japanese brackets, match both half-width `[]` and full-width `【】`
- Test patterns against the sample titles from `analyze-feed.py`
- Remember: `episodeFilters` and `staticClassifiers` patterns are case-insensitive; `titleExtractor` and `numberingExtractor` patterns are case-sensitive

---

## Common Pitfalls

1. **Forgetting the catch-all classifier**: a titleClassifier without a catch-all leaves unmatched episodes ungrouped. Always add a classifier without `pattern` at the end (omit the field; `null` fails validation).

2. **Classifier order matters**: Classifiers evaluate first-to-last. Put narrow patterns before broad ones, or episodes get claimed by the wrong group.

3. **One root entry per preset**: A podcast that moved feeds still gets one root index entry. Put both URLs in its `feedUrlHints`; a second entry with the same `id` fails validation.

4. **Missing `id` match**: The `id` in meta.json must match the directory name. The `id` in playlist JSON must match the filename.

5. **episodeFilters logic**: Within one rule, all fields must match (AND). Across rules, `require` includes an episode that matches ANY rule (OR) and `exclude` rejects an episode that matches ANY rule (OR). A definition with both first includes matching episodes, then removes excluded ones.

6. **groupItem.titleExtractor on titleClassifier**: titleClassifier ignores `groupItem.titleExtractor` (the editor drops it on save). Group names come from each classifier's `displayName`. `episodeItem.titleExtractor` still works for transforming episode titles within groups.

7. **Confusing the two titleExtractors**: `groupItem.titleExtractor` generates **group titles** (season/series names). `episodeItem.titleExtractor` transforms **episode display names**. Putting an episode-title pattern (like `「(.+?)」`) in `groupItem` produces nonsensical group names. When the podcast has no named arcs, use `"source": "seasonNumber"` with a template like `"Season ${0}"` for clean group labels.

8. **Legacy shapes**: The v8 schema rejects v4 fields and old value formats. Use `grouping.by` (not `resolverType`), `grouping.staticClassifiers` with `{ "source", "pattern" }` matchers (not `groups` with string patterns), `groupListing`/`groupItem` (not `groupList`), `episodeListing`/`episodeItem` (not `episodeList`), and `template: "${1}"` (not `group: 1`).
