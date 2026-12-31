#!/usr/bin/env bash
# Set up GitHub repository rulesets and Pages for audiflow-preset.
# Requires: gh CLI authenticated with admin access.
#
# Usage: ./scripts/setup-github-rulesets.sh
#
# Branch model: two long-lived branches, main (promoted/stable, auto-tagged
# prod/v*) and develop (current-major integration, auto-tagged dev/v*).
# Data lives under presets/ on both. Deploys are driven by tags: pushing a
# prod/v*.* or dev/v*.* tag runs deploy-pages.yml, which publishes a Pages
# artifact (Pages source = GitHub Actions, no deploy branch).
#
# Bypass actors:
#   - RepositoryRole ID 5 (admin) - repo owner can bypass
#   - audiflow-ci-bot (Integration 3096359) - CI pushes version bumps
# The validate check is NOT required in the ruleset: validate.yml only runs
# when presets/**, schema/** or the workflow itself changes, so a required
# check would block unrelated PRs. The CLA check is required.
#
# Rulesets are matched by name and updated in place, so re-running the
# script converges to this configuration instead of adding duplicates.

set -euo pipefail

REPO="audiflow/audiflow-preset"

# Creates the ruleset named $1 from the JSON on stdin, or replaces it if a
# ruleset with that name already exists.
upsert_ruleset() {
  local name="$1"
  local body id
  body="$(cat)"
  id="$(gh api "repos/${REPO}/rulesets" --jq ".[] | select(.name == \"${name}\") | .id" | head -n1)"
  if [ -n "$id" ]; then
    echo "=== Updating ruleset: ${name} (${id}) ==="
    gh api "repos/${REPO}/rulesets/${id}" --method PUT --input - <<<"$body" >/dev/null
  else
    echo "=== Creating ruleset: ${name} ==="
    gh api "repos/${REPO}/rulesets" --method POST --input - <<<"$body" >/dev/null
  fi
}

upsert_ruleset "base-branches" <<'EOF'
{
  "name": "base-branches",
  "target": "branch",
  "enforcement": "active",
  "conditions": {
    "ref_name": {
      "include": ["refs/heads/main", "refs/heads/develop"],
      "exclude": []
    }
  },
  "bypass_actors": [
    {
      "actor_id": 5,
      "actor_type": "RepositoryRole",
      "bypass_mode": "always"
    },
    {
      "actor_id": 3096359,
      "actor_type": "Integration",
      "bypass_mode": "always"
    }
  ],
  "rules": [
    {
      "type": "deletion"
    },
    {
      "type": "non_fast_forward"
    },
    {
      "type": "pull_request",
      "parameters": {
        "required_approving_review_count": 1,
        "dismiss_stale_reviews_on_push": true,
        "require_code_owner_review": true,
        "require_last_push_approval": false,
        "required_review_thread_resolution": true,
        "require_extra_approval_for_unattributed_changes": true,
        "allowed_merge_methods": ["merge"]
      }
    },
    {
      "type": "creation"
    },
    {
      "type": "required_status_checks",
      "parameters": {
        "strict_required_status_checks_policy": true,
        "do_not_enforce_on_create": false,
        "required_status_checks": [
          {
            "context": "cla / cla-check",
            "integration_id": 15368
          }
        ]
      }
    }
  ]
}
EOF

# Kept disabled: base-branches already blocks deletion of main and develop.
upsert_ruleset "prevent deletion" <<'EOF'
{
  "name": "prevent deletion",
  "target": "branch",
  "enforcement": "disabled",
  "conditions": {
    "ref_name": {
      "include": ["~DEFAULT_BRANCH", "refs/heads/develop"],
      "exclude": []
    }
  },
  "bypass_actors": [],
  "rules": [
    {
      "type": "deletion"
    }
  ]
}
EOF

echo "=== Configuring GitHub Pages: source = GitHub Actions ==="
if gh api "repos/${REPO}/pages" >/dev/null 2>&1; then
  gh api "repos/${REPO}/pages" --method PUT -f build_type=workflow >/dev/null
else
  gh api "repos/${REPO}/pages" --method POST -f build_type=workflow >/dev/null
fi

echo ""
echo "=== Done ==="
