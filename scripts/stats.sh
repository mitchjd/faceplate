#!/bin/sh
# How Faceplate is doing: downloads of each release file, stars and forks, and the last 14 days of traffic.
# GitHub keeps traffic for 14 days only, so each run also appends a dated line to build/stats.csv.
# Usage: scripts/stats.sh   (needs the gh CLI, signed in with access to the repo)
set -eu
cd "$(dirname "$0")/.."
REPO=mitchjd/faceplate

echo "Downloads"
gh api "repos/$REPO/releases" --paginate --jq '.[] | .tag_name as $t | .assets[] | "  \($t)  \(.name)  \(.download_count)"'
TOTAL=$(gh api "repos/$REPO/releases" --paginate --jq '[.[].assets[].download_count] | add // 0')
echo "  total: $TOTAL"

gh api "repos/$REPO" --jq '"Stars \(.stargazers_count), forks \(.forks_count), watchers \(.subscribers_count)"'

VIEWS=$(gh api "repos/$REPO/traffic/views" --jq '"\(.count) \(.uniques)"')
CLONES=$(gh api "repos/$REPO/traffic/clones" --jq '"\(.count) \(.uniques)"')
echo "Last 14 days: ${VIEWS% *} views from ${VIEWS#* } people, ${CLONES% *} clones from ${CLONES#* } people"
echo "Top referrers:"
gh api "repos/$REPO/traffic/popular/referrers" --jq '.[] | "  \(.referrer)  \(.count) views, \(.uniques) people"'

mkdir -p build
[ -f build/stats.csv ] || echo "date,downloads,views_14d,visitors_14d,clones_14d" > build/stats.csv
echo "$(date +%F),$TOTAL,${VIEWS% *},${VIEWS#* },${CLONES% *}" >> build/stats.csv
