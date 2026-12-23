#!/bin/bash
# Publishes the version in bundle/Info.plist as a GitHub release that running copies of
# Lumen update to. The only way to release: a release without appcast.xml, or with a build
# number that isn't higher, would cut every installed copy off from updates.
#
#   ./Scripts/release.sh            build, sign and publish
#   ./Scripts/release.sh --dry-run  everything but publishing
#
# The release notes are ReleaseNotes/<version>.md, committed with the version.
# The update is signed with the EdDSA key in the login keychain (account below), whose
# public half is SUPublicEDKey in Info.plist.
set -euo pipefail
cd "$(dirname "$0")/.."

DRY_RUN=no
[[ "${1:-}" != "--dry-run" ]] || DRY_RUN=yes
KEY_ACCOUNT="com.denizmaral.Lumen"
info() { plutil -extract "$1" raw bundle/Info.plist; }
VERSION="$(info CFBundleShortVersionString)"
BUILD="$(info CFBundleVersion)"
TAG="v${VERSION}"
NOTES="ReleaseNotes/${VERSION}.md"
FEED="$(info SUFeedURL)"
RELEASES="${FEED%/latest/download/*}"                  # https://github.com/<owner>/<repo>/releases
REPO="${RELEASES#https://github.com/}"; REPO="${REPO%/releases}"

[[ -s "${NOTES}" ]] || { echo "Write the release notes in ${NOTES} first." >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "Commit your changes first." >&2; exit 1; }

# Installed copies read the feed without logging in to GitHub.
if [[ "$(gh repo view "${REPO}" --json visibility --jq .visibility)" != PUBLIC ]]; then
    echo "${REPO} is not public: installed copies could not read the update feed." >&2
    [[ "${DRY_RUN}" == yes ]] || exit 1
fi

# Sparkle compares CFBundleVersion, so it has to grow with every release.
# The newest release with an appcast counts: installed copies come from there.
LAST_TAG="$(gh api --paginate "repos/${REPO}/releases" \
    --jq '.[] | select(.draft | not) | select(any(.assets[]; .name == "appcast.xml")) | .tag_name' | sed -n 1p)"
if [[ -z "${LAST_TAG}" ]]; then
    echo "No release has an appcast yet: no installed copy can update, so any build number will do."
else
    LAST_BUILD="$(gh release download "${LAST_TAG}" --repo "${REPO}" --pattern appcast.xml --output - |
        sed -n 's:.*<sparkle\:version>\([0-9]*\)</sparkle\:version>.*:\1:p' | sort -n | tail -1)"
    [[ -n "${LAST_BUILD}" ]] || { echo "No build number in the appcast of ${LAST_TAG}." >&2; exit 1; }
    (( BUILD > LAST_BUILD )) || { echo "CFBundleVersion ${BUILD} must be higher than ${LAST_BUILD} (${LAST_TAG})." >&2; exit 1; }
fi

swift test
./Scripts/build-app.sh

OUT="$(mktemp -d)"
trap 'rm -rf "${OUT}"' EXIT
ditto -c -k --keepParent Lumen.app "${OUT}/Lumen-${VERSION}.zip"
cp "${NOTES}" "${OUT}/Lumen-${VERSION}.md"             # generate_appcast picks up the notes by name

.build/artifacts/sparkle/Sparkle/bin/generate_appcast --account "${KEY_ACCOUNT}" --embed-release-notes \
    --download-url-prefix "${RELEASES}/download/${TAG}/" "${OUT}"
grep -q 'sparkle:edSignature=' "${OUT}/appcast.xml" || { echo "The update is not signed." >&2; exit 1; }

if [[ "${DRY_RUN}" == yes ]]; then
    cat "${OUT}/appcast.xml"
    exit 0
fi
gh release create "${TAG}" "${OUT}/Lumen-${VERSION}.zip" "${OUT}/appcast.xml" --repo "${REPO}" \
    --target "$(git rev-parse HEAD)" --title "Lumen ${VERSION}" --notes-file "${NOTES}"
