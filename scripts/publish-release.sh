#!/usr/bin/env bash
# Publish (or complete) the GitHub release for the current version.
#
#  - Version: taken from the tag when run on a tag push, otherwise from
#    metamodule/module.prop. Tag name = "v<version>".
#  - Release notes: the "# v<version> Changelog" section of
#    metamodule/meta-overlayfs-changelog.md.
#  - Release missing           -> created with the zip and the notes.
#  - Release without the zip   -> zip uploaded and notes updated.
#  - Release already complete  -> left alone (set FORCE=true to redo it).
#
# Env: GITHUB_REF, GITHUB_SHA, GITHUB_REPOSITORY, GH_TOKEN, ZIP_DIR (default: dist), FORCE.
set -euo pipefail

ZIP_DIR="${ZIP_DIR:-dist}"
FORCE="${FORCE:-false}"
CHANGELOG="metamodule/meta-overlayfs-changelog.md"
PROP_VERSION="$(grep -m1 '^version=' metamodule/module.prop | cut -d= -f2-)"

if [[ "${GITHUB_REF:-}" == refs/tags/* ]]; then
    TAG="${GITHUB_REF#refs/tags/}"
    VER="${TAG#v}"
else
    VER="$PROP_VERSION"
    TAG="v$VER"
fi
if [[ "$VER" != "$PROP_VERSION" ]]; then
    echo "::error::tag $TAG does not match module.prop version $PROP_VERSION: refusing to attach a zip of another version"
    exit 1
fi

ZIP="$(find "$ZIP_DIR" -name 'meta-overlayfs-v*.zip' | head -n 1)"
[[ -n "$ZIP" ]] || { echo "::error::module zip not found in $ZIP_DIR"; exit 1; }
NAME="$(basename "$ZIP")"

# Release notes from the changelog section of this version.
awk -v h="# v${VER} Changelog" '$0 == h {f=1; next} /^# v.* Changelog$/ {if (f) exit} f' "$CHANGELOG" >notes.md
if ! grep -q '[^[:space:]]' notes.md; then
    echo "::warning::no '# v${VER} Changelog' section in $CHANGELOG, using a generic note"
    printf 'Release %s\n' "$TAG" >notes.md
fi
echo "--- notes for $TAG ---"
cat notes.md
echo "----------------------"

if gh release view "$TAG" --repo "$GITHUB_REPOSITORY" >/dev/null 2>&1; then
    HAS_ZIP="$(gh release view "$TAG" --repo "$GITHUB_REPOSITORY" --json assets --jq "[.assets[].name] | index(\"$NAME\") != null")"
    if [[ "$HAS_ZIP" == "true" && "$FORCE" != "true" ]]; then
        echo "Release $TAG already has $NAME: nothing to do."
        exit 0
    fi
    echo "Completing existing release $TAG"
    gh release edit "$TAG" --repo "$GITHUB_REPOSITORY" --title "$TAG" --notes-file notes.md
    gh release upload "$TAG" "$ZIP" --repo "$GITHUB_REPOSITORY" --clobber
else
    echo "Creating release $TAG"
    gh release create "$TAG" "$ZIP" --repo "$GITHUB_REPOSITORY" \
        --target "${GITHUB_SHA:-main}" --title "$TAG" --notes-file notes.md --latest
fi
