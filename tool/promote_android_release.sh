#!/usr/bin/env bash
set -euo pipefail
cd "$GITHUB_WORKSPACE"
url="https://github.com/$GITHUB_REPOSITORY/releases/download/$TAG"
download() {
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --max-time 240 --retry 3 --output "$2" "$1"
}
branches="repos/$GITHUB_REPOSITORY/git/matching-refs/heads/updates"
existing=$(gh api "$branches" --jq '.[] | select(.ref == "refs/heads/updates") | .object.sha')
previous=()
if [[ -n "$existing" ]]; then
    gh api "repos/$GITHUB_REPOSITORY/contents/stable.json?ref=$existing" > "$RELEASE_DIR/previous-api.json"
    jq -r .content "$RELEASE_DIR/previous-api.json" | base64 --decode > "$RELEASE_DIR/previous.json"
    previous=("$RELEASE_DIR/previous.json")
fi
cp "docs/releases/$TAG.md" "$RELEASE_DIR/notes.md"
if [[ "${1:-}" == preflight ]]; then
    node tool/release_manifest.mjs create "$RELEASE_DIR" "$TAG" "$GITHUB_REPOSITORY" \
        "$(date -u +%FT%TZ)" "${previous[@]}"
    exit 0
fi

for abi in '' arm64-v8a armeabi-v7a x86_64; do
    apk="ng-jizhang${abi:+-$abi}.apk"
    download "$url/$apk" "$RELEASE_DIR/$apk"
    download "$url/$apk.sha256" "$RELEASE_DIR/$apk.sha256"
    expected=$(cut -d ' ' -f 1 "$RELEASE_DIR/$apk.sha256")
    [[ "$(sha256sum "$RELEASE_DIR/$apk" | cut -d ' ' -f 1)" == "$expected" ]]
    bash tool/verify_release_apk.sh "$abi"
done
actual=$(sha256sum "$RELEASE_DIR/ng-jizhang.apk" | cut -d ' ' -f 1)
gh release view "$TAG" --json publishedAt,isDraft,isPrerelease,body > "$RELEASE_DIR/release.json"
published=$(jq -r 'select(.isDraft == false and .isPrerelease == false).publishedAt // empty' \
    "$RELEASE_DIR/release.json")
test -n "$published"
jq -j '.body // ""' "$RELEASE_DIR/release.json" > "$RELEASE_DIR/notes.md"
node tool/release_manifest.mjs create "$RELEASE_DIR" "$TAG" "$GITHUB_REPOSITORY" "$published" "${previous[@]}"
export RELEASE_SOURCE_SHA
RELEASE_SOURCE_SHA=$(git rev-parse HEAD)
python3 tool/gitee_release.py prepare
export VERIFIED_GITEE_RELEASE_URL
VERIFIED_GITEE_RELEASE_URL=$(cat "$RELEASE_DIR/gitee-download-url")
node tool/release_manifest.mjs create "$RELEASE_DIR" "$TAG" "$GITHUB_REPOSITORY" "$published" "${previous[@]}"
# Mirrors are optional. If configured they must already serve the identical APK.
if [[ -n "${APK_FALLBACK_URLS:-}" ]]; then
    jq -r '.[]' <<< "$APK_FALLBACK_URLS" > "$RELEASE_DIR/mirrors.txt"
    while IFS= read -r mirror; do
        download "$mirror" "$RELEASE_DIR/mirror.apk"
        [[ "$(sha256sum "$RELEASE_DIR/mirror.apk" | cut -d ' ' -f 1)" == "$actual" ]]
    done < "$RELEASE_DIR/mirrors.txt"
    rm -f "$RELEASE_DIR/mirror.apk"
fi
python3 tool/gitee_release.py promote
base64 -w0 "$RELEASE_DIR/stable.json" > "$RELEASE_DIR/stable.b64"
if [[ -n "$existing" ]]; then
    sha=$(jq -r .sha "$RELEASE_DIR/previous-api.json")
    gh api --method PUT "repos/$GITHUB_REPOSITORY/contents/stable.json" \
        -f message="Publish stable update $TAG" -f branch=updates -f sha="$sha" \
        -F content=@"$RELEASE_DIR/stable.b64" > /dev/null
else
    api="repos/$GITHUB_REPOSITORY/git"
    blob=$(gh api --method POST "$api/blobs" -f encoding=base64 \
        -F content=@"$RELEASE_DIR/stable.b64" --jq .sha)
    tree=$(jq -n --arg sha "$blob" '{tree:[{path:"stable.json",mode:"100644",type:"blob",sha:$sha}]}' |
        gh api --method POST "$api/trees" --input - --jq .sha)
    commit=$(jq -n --arg tree "$tree" --arg tag "$TAG" '{tree:$tree,message:("Publish stable update " + $tag)}' |
        gh api --method POST "$api/commits" --input - --jq .sha)
    gh api --method POST "$api/refs" -f ref=refs/heads/updates -f sha="$commit" > /dev/null
fi

download "https://raw.githubusercontent.com/$GITHUB_REPOSITORY/updates/stable.json?release=$TAG" "$RELEASE_DIR/live-stable.json"
cmp "$RELEASE_DIR/stable.json" "$RELEASE_DIR/live-stable.json"
gh release edit "$TAG" --latest
