#!/bin/bash
# Build unsigned app with xcodebuild; on failure surface real error lines
# as GitHub Actions ::error:: annotations so they are readable via the
# public check-runs annotations API without downloading artifacts.
# NOTE: macOS bash 3.2 + set -u mangles non-ASCII text adjacent to
# variables; keep messages ASCII and brace every variable expansion.
set -uo pipefail

mkdir -p build

xcodebuild build \
  -project TeweiRocket.xcodeproj \
  -scheme TeweiRocket \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM="" \
  2>&1 | tee build/xcodebuild.log
status=${PIPESTATUS[0]}

if [ "${status}" -ne 0 ]; then
  echo "::error::xcodebuild failed with exit code ${status}; error lines follow"
  # Emit up to 30 unique error lines as annotations (escape % and newlines).
  grep -E "error:|Undefined symbols|symbol\(s\) not found|ld: |BUILD FAILED" build/xcodebuild.log | sort -u | head -n 30 | while IFS= read -r line; do
    esc=$(printf '%s' "${line}" | sed 's/%/%25/g')
    echo "::error::${esc}"
  done
  echo "----- last 60 lines of xcodebuild.log -----"
  tail -n 60 build/xcodebuild.log
  exit "${status}"
fi

echo "::notice::xcodebuild succeeded"

# Rebuild trigger: previous run never got a macOS runner (capacity).
