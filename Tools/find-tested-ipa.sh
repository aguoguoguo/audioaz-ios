#!/bin/bash
# Prints the ID of a passed pull request run that tested and built exactly the code checked out here.
# Prints nothing if there isn't one. Needs gh, and GH_REPO set to owner/repo.
set -euo pipefail

# Two commits with the same tree have the same files, byte for byte.
tree=$(git rev-parse 'HEAD^{tree}')

# Runs from forks don't count: anyone can change what those upload.
runs=$(gh api "repos/$GH_REPO/actions/artifacts?name=AudioAZ-iPhone-$tree&per_page=100" --jq '
    .artifacts[] | select(.expired | not) | .workflow_run
    | select(.head_repository_id == .repository_id) | .id')

for run in $runs; do
    # "success" means the tests passed too, not only the build.
    passed=$(gh api "repos/$GH_REPO/actions/runs/$run" --jq '
        .event == "pull_request" and .conclusion == "success" and .path == ".github/workflows/build_ipa.yml"')
    if [[ "$passed" == true ]]; then
        echo "$run"
        exit 0
    fi
done
