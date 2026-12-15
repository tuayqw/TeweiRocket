#!/bin/bash
# Build the app with xcodebuild and ad-hoc sign every bundle, so the
# resulting IPA carries a complete signature structure (LC_CODE_SIGNATURE,
# CodeDirectory, embedded entitlements) that third-party re-signing tools
# can replace with a real certificate. A fully unsigned build has no
# signature space to inject into, which made re-signing tools fail with
# "CodeDirectory does not match Mach-O" and drop the Packet Tunnel
# entitlement (VPN save then fails with permission denied).
#
# Strategy:
#   1. Try xcodebuild ad-hoc signing (CODE_SIGN_IDENTITY="-").
#      Xcode may refuse ad-hoc signing when entitlements require a
#      provisioning profile, so on failure:
#   2. Fall back to an unsigned xcodebuild, then ad-hoc sign manually
#      with codesign (inside-out: frameworks, appex, main app),
#      embedding each target's entitlements file.
# Either way the manual codesign pass runs last to guarantee the
# entitlements are embedded exactly as written in the repo.
#
# On failure surface real error lines as GitHub Actions ::error::
# annotations so they are readable via the public check-runs
# annotations API without downloading artifacts.
# NOTE: macOS bash 3.2 + set -u mangles non-ASCII text adjacent to
# variables; keep messages ASCII and brace every variable expansion.
set -uo pipefail

mkdir -p build
: > build/xcodebuild.log

run_xcodebuild() {
  # Extra signing settings are passed as arguments.
  xcodebuild build \
    -project TeweiRocket.xcodeproj \
    -scheme TeweiRocket \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath build/DerivedData \
    CODE_SIGN_STYLE=Manual \
    DEVELOPMENT_TEAM="" \
    "$@" \
    2>&1 | tee -a build/xcodebuild.log
  return "${PIPESTATUS[0]}"
}

echo "::notice::xcodebuild with ad-hoc signing"
run_xcodebuild \
  CODE_SIGNING_ALLOWED=YES \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="-" \
  AD_HOC_CODE_SIGNING_ALLOWED=YES
status=$?

if [ "${status}" -ne 0 ]; then
  echo "::notice::ad-hoc xcodebuild failed (exit ${status}); retrying unsigned, will codesign manually"
  run_xcodebuild \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY=""
  status=$?
fi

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

echo "::notice::xcodebuild succeeded; ad-hoc signing bundles inside-out"

APP_PATH="build/DerivedData/Build/Products/Release-iphoneos/TeweiRocket.app"
if [ ! -d "${APP_PATH}" ]; then
  APP_PATH="$(find build/DerivedData -path '*Release-iphoneos/TeweiRocket.app' -maxdepth 6 | head -n 1)"
fi
if [ -z "${APP_PATH}" ] || [ ! -d "${APP_PATH}" ]; then
  echo "::error::TeweiRocket.app not found under build/DerivedData"
  find build/DerivedData -name '*.app' | head -n 20
  exit 1
fi
echo "App: ${APP_PATH}"

sign_bundle() {
  # $1 = bundle path, $2 = entitlements file (optional)
  if [ -n "${2:-}" ]; then
    codesign --force --sign - --timestamp=none \
      --entitlements "${2}" "${1}" 2>&1 | tee -a build/xcodebuild.log
  else
    codesign --force --sign - --timestamp=none "${1}" 2>&1 | tee -a build/xcodebuild.log
  fi
  return "${PIPESTATUS[0]}"
}

fail=0

# 1. Embedded frameworks (Libbox) first.
for fw in "${APP_PATH}/Frameworks/"*.framework; do
  [ -d "${fw}" ] || continue
  echo "codesign framework: ${fw}"
  sign_bundle "${fw}" || fail=1
done

# 2. App extensions with their entitlements.
for appex in "${APP_PATH}/PlugIns/"*.appex; do
  [ -d "${appex}" ] || continue
  name="$(basename "${appex}" .appex)"
  ent="${name}/${name}.entitlements"
  echo "codesign appex: ${appex} (entitlements: ${ent})"
  if [ -f "${ent}" ]; then
    sign_bundle "${appex}" "${ent}" || fail=1
  else
    echo "::error::entitlements file not found: ${ent}"
    fail=1
  fi
done

# 3. Main app last, sealing everything inside.
echo "codesign app: ${APP_PATH}"
sign_bundle "${APP_PATH}" "TeweiRocket/TeweiRocket.entitlements" || fail=1

if [ "${fail}" -ne 0 ]; then
  echo "::error::ad-hoc codesign failed; see build/xcodebuild.log"
  tail -n 60 build/xcodebuild.log
  exit 1
fi

# Verify signature structure and show embedded entitlements in the log.
codesign --verify --deep --strict --verbose=2 "${APP_PATH}" 2>&1 | tee -a build/xcodebuild.log
verify_status="${PIPESTATUS[0]}"
if [ "${verify_status}" -ne 0 ]; then
  echo "::error::codesign --verify failed with exit code ${verify_status}"
  exit "${verify_status}"
fi
echo "----- app entitlements -----"
codesign -d --entitlements :- "${APP_PATH}" 2>&1 | tee -a build/xcodebuild.log
for appex in "${APP_PATH}/PlugIns/"*.appex; do
  [ -d "${appex}" ] || continue
  echo "----- ${appex} entitlements -----"
  codesign -d --entitlements :- "${appex}" 2>&1 | tee -a build/xcodebuild.log
done

echo "::notice::ad-hoc signing done; IPA is ready for re-signing"
