# Releases

farrier publishes one crate, `farrier-service`, to crates.io. Every other crate stays `publish = false`.

## Version

The version is `[workspace.package] version` in `Cargo.toml`, semver for the Rust API of `farrier-service` (0.x: a minor bump may break it).

## Tag

A release is a `vX.Y.Z` tag whose version equals `Cargo.toml`'s; the publish job refuses a tag that does not match.

## Build and test

`just check` on the local pipeline builds and tests every commit. Its `package` gate packs `farrier-service` from its `include` list and builds the tarball on its own (`cargo publish --dry-run`), so a release never needs the repo.

## Publish

The `publish-farrier-service` job in `.gitlab-ci.yml` runs on the tag, on the GitLab.com mirror's shared runner, with crates.io trusted publishing: GitLab's OIDC token is exchanged for a short-lived crates.io token, revoked after the publish. No token is stored in CI variables.

The job is idempotent: a version already on crates.io ends it green without publishing again.

## Steps

1. Bump `version` in `Cargo.toml` and land it.
2. Tag the commit `vX.Y.Z` and push the tag to the GitLab.com mirror.
3. Check the job and the crate page on crates.io.
