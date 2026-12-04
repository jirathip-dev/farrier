#!/bin/sh
# release.sh build|sign|seal|publish: the steps of .drover/pipelines/publish.toml. The run's checkout is gone once
# the publish card is approved, so the files wait in the pipeline cache under release/<sha>.
set -eu
project=guyjrt/farrier
api=https://gitlab.com/api/v4/projects/guyjrt%2Ffarrier
triple=aarch64-apple-darwin
sha=$(git rev-parse HEAD)
if git merge-base --is-ancestor HEAD refs/heads/main; then tag="build-$(echo "$sha" | cut -c1-7)"; else tag="build-staging-$(echo "$sha" | cut -c1-7)"; fi
dist="${DROVER_CACHE:?run me from a drover pipeline step}/release/$sha"
bin="$dist/farrier-$triple"

verify() {
  "$bin" release verify "$dist" --repo "$project" --tag "$tag" --sha "$sha" \
    --bin farrier --key release.pub --key release-backup.pub
}

gitlab() {
  printf 'header = "PRIVATE-TOKEN: %s"\n' "${GITLAB_TOKEN:?}" | curl -K - -fsS "$@"
}

case "${1:-}" in
build)
  FARRIER_BUILD=$sha cargo build --release --locked -p farrier
  rm -rf "$dist" && mkdir -p "$dist"
  cp "${CARGO_TARGET_DIR:-target}/release/farrier" "$bin"
  ;;
sign)
  : "${MACOS_CERT_P12:?}" "${MACOS_CERT_PASSWORD:?}" "${APPLE_ID:?}" "${APPLE_TEAM_ID:?}" "${APPLE_APP_PASSWORD:?}"
  tmp=$(mktemp -d)
  kc="$tmp/release.keychain-db"
  old=$(security list-keychains -d user | tr -d '"')
  # shellcheck disable=SC2086
  trap 'security list-keychains -d user -s $old; security delete-keychain "$kc" 2>/dev/null; rm -rf "$tmp"' EXIT
  pw=$(openssl rand -hex 16)
  security create-keychain -p "$pw" "$kc"
  security set-keychain-settings -lut 3600 "$kc"
  security unlock-keychain -p "$pw" "$kc"
  printf %s "$MACOS_CERT_P12" | base64 --decode >"$tmp/cert.p12"
  security import "$tmp/cert.p12" -k "$kc" -P "$MACOS_CERT_PASSWORD" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$pw" "$kc" >/dev/null
  # shellcheck disable=SC2086
  security list-keychains -d user -s "$kc" $old
  codesign --force --timestamp --options runtime --identifier farrier --keychain "$kc" \
    --sign "Developer ID Application" "$bin"
  ditto -c -k --keepParent "$bin" "$tmp/farrier.zip"
  xcrun notarytool submit "$tmp/farrier.zip" --wait \
    --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD"
  codesign -v -R=notarized --check-notarization "$bin"
  ;;
seal)
  (cd "$dist" && rm -f SHA256SUMS SHA256SUMS.minisig && shasum -a 256 farrier-* >SHA256SUMS)
  key=$(mktemp)
  trap 'rm -f "$key"' EXIT
  printf '%s\n' "${MINISIGN_SECRET_KEY:?}" >"$key"
  minisign -S -s "$key" -m "$dist/SHA256SUMS" -t "$project $tag $sha"
  verify
  ;;
publish)
  test -f "$dist/SHA256SUMS.minisig" || { echo "no sealed release in $dist: rerun the run" >&2; exit 1; }
  verify
  links="[]"
  for f in "$dist"/*; do
    name=$(basename "$f")
    url="$api/packages/generic/farrier/$tag/$name"
    gitlab --upload-file "$f" "$url" >/dev/null
    links=$(echo "$links" | jq -c --arg n "$name" --arg u "$url" '. + [{name: $n, url: $u, link_type: "package"}]')
  done
  jq -n --arg t "$tag" --arg s "$sha" --argjson l "$links" \
    '{tag_name: $t, ref: $s, name: $t, description: $s, assets: {links: $l}}' |
    gitlab -X POST -H 'Content-Type: application/json' --data @- "$api/releases" >/dev/null
  echo "published $tag"
  rm -rf "$dist"
  gitlab "$api/releases?per_page=100" |
    jq -r '.[] | select((.tag_name | startswith("build-staging-")) and ((.created_at | sub("\\.[0-9]+"; "") | fromdateiso8601) < now - 1209600)) | .tag_name' |
    while read -r old; do
      gitlab -X DELETE "$api/releases/$old" >/dev/null
      gitlab -X DELETE "$api/repository/tags/$old" >/dev/null
      gitlab "$api/packages?package_name=farrier&package_version=$old" | jq -r '.[].id' |
        while read -r id; do gitlab -X DELETE "$api/packages/$id" >/dev/null; done
      echo "pruned $old"
    done
  ;;
*)
  echo "usage: release.sh build|sign|seal|publish" >&2
  exit 2
  ;;
esac
