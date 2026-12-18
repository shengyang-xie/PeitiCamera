#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
output=${IPA_OUTPUT_DIR:-"$HOME/IPA/PetiteCamera"}
mkdir -p "$output"
work=$(mktemp -d "${TMPDIR:-/tmp}/PetiteCamera.XXXXXX")
trap 'rm -rf "$work"' EXIT
archive="$work/PetiteCamera.xcarchive"

xcodebuild archive \
  -project PetiteCamera/PetiteCamera.xcodeproj \
  -scheme PetiteCamera -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$archive" \
  CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=8G45UN9BQV \
  PRODUCT_BUNDLE_IDENTIFIER=com.adhoc.dev \
  CODE_SIGN_IDENTITY='iPhone Distribution' \
  PROVISIONING_PROFILE_SPECIFIER=desc-adhoc

xcodebuild -exportArchive -archivePath "$archive" \
  -exportOptionsPlist ci/ExportOptions.plist -exportPath "$work/export"

set -- "$work/export/"*.ipa
if [[ $# != 1 || ! -s "$1" ]]; then
  echo 'Expected exactly one exported IPA' >&2
  exit 1
fi
commit=$(git rev-parse --short HEAD)
file="$output/PetiteCamera-${BUILD_NUMBER:-local}-${commit}-$(date +%Y%m%d-%H%M%S).ipa"
mv "$1" "$file"
printf 'IPA: %s\n' "$file"
mkdir -p dist
cp "$file" dist/PetiteCamera.ipa

if [[ -z "${JENKINS_URL:-}" && -z "${JENKINS_HOME:-}" ]]; then
  open -R "$file" || printf 'IPA 已保存，但无法在 Finder 中显示：%s\n' "$file" >&2
fi
