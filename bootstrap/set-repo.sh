#!/usr/bin/env bash
# Replaces the repo URL placeholder in every Argo CD manifest.
set -euo pipefail
URL="${1:?usage: set-repo.sh <git repo url>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
grep -rl 'REPO_URL_PLACEHOLDER' "$ROOT/gitops" | xargs -r sed -i "s#REPO_URL_PLACEHOLDER#$URL#g"
echo "Set repo URL to $URL"
