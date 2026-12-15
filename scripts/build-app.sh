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
# NOTE: Apple codesign strips restricted entitlements (such as
# com.apple.developer.networking.networkextension) when signing ad-hoc
# without a provisioning profile, leaving an empty entitlements dict.
# Verified on build 12: signature structure present, entitlements
# empty. So after codesign seals each bundle's resources, ldid
# re-signs the Mach-O binaries with the repo entitlements files,
# which embeds them verbatim. Order matters for CodeResources
# sealing: framework -> appex (codesign, then ldid its binary) ->
# main app (codesign seals the appex CDHash, then ldid its binary;
# the main executable is not sealed by its own CodeResources).
# The build fails if packet-tunnel-provider is not embedded.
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

# 2. App extensions: codesign seals resources (entitlements stripped
#    by codesign, restored by ldid below).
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

# ldid embeds restricted entitlements verbatim in ad-hoc signatures.
# Build 13 used the Homebrew ldid and the entitlements gate failed for
# both bundles (either that ldid build did not embed, or codesign -d
# could not read back an ldid signature). Use the pinned Procursus
# ldid release instead (verified locally to embed these entitlements
# into the build 12 binaries), fall back to Homebrew, and gate on
# "ldid -e" reading slot 5 directly rather than on codesign -d.
LDID=""
ldid_arch="$(uname -m)"
case "${ldid_arch}" in
  arm64) ldid_asset="ldid_macosx_arm64" ;;
  *) ldid_asset="ldid_macosx_x86_64" ;;
esac
ldid_url="https://github.com/ProcursusTeam/ldid/releases/download/v2.1.5-procursus8/${ldid_asset}"
for attempt in 1 2 3; do
  if curl -fsSL --retry 2 -o build/ldid "${ldid_url}" && chmod +x build/ldid && build/ldid 2>&1 | head -n 1; then
    LDID="build/ldid"
    break
  fi
  echo "ldid download attempt ${attempt} failed"
  sleep 3
done
if [ -z "${LDID}" ]; then
  echo "falling back to Homebrew ldid"
  if ! command -v ldid >/dev/null 2>&1; then
    brew install ldid 2>&1 | tee -a build/xcodebuild.log
  fi
  if command -v ldid >/dev/null 2>&1; then
    LDID="ldid"
  else
    echo "::error::ldid unavailable (download and brew both failed)"
    fail=1
  fi
fi
echo "using ldid: ${LDID}"
"${LDID}" 2>&1 | head -n 2 | tee -a build/xcodebuild.log || true

# 3. ldid the appex binaries before the app seals their CDHash.
for appex in "${APP_PATH}/PlugIns/"*.appex; do
  [ -d "${appex}" ] || continue
  name="$(basename "${appex}" .appex)"
  ent="${name}/${name}.entitlements"
  exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${appex}/Info.plist")"
  bid="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${appex}/Info.plist")"
  echo "ldid appex binary: ${appex}/${exe} (entitlements: ${ent}, id: ${bid})"
  "${LDID}" "-I${bid}" "-S${ent}" "${appex}/${exe}" 2>&1 | tee -a build/xcodebuild.log
  if [ "${PIPESTATUS[0]}" -ne 0 ]; then
    echo "::error::ldid failed for ${appex}/${exe}"
    fail=1
  fi
  echo "----- ${appex}/${exe} entitlements after ldid -----"
  "${LDID}" -e "${appex}/${exe}" 2>&1 | tee -a build/xcodebuild.log
done

# 4. Main app codesign, sealing everything inside.
echo "codesign app: ${APP_PATH}"
sign_bundle "${APP_PATH}" "TeweiRocket/TeweiRocket.entitlements" || fail=1

# 5. ldid the main binary to embed its entitlements.
app_exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${APP_PATH}/Info.plist")"
app_bid="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${APP_PATH}/Info.plist")"
echo "ldid app binary: ${APP_PATH}/${app_exe} (id: ${app_bid})"
"${LDID}" "-I${app_bid}" "-STeweiRocket/TeweiRocket.entitlements" "${APP_PATH}/${app_exe}" 2>&1 | tee -a build/xcodebuild.log
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
  echo "::error::ldid failed for ${APP_PATH}/${app_exe}"
  fail=1
fi
echo "----- ${APP_PATH}/${app_exe} entitlements after ldid -----"
"${LDID}" -e "${APP_PATH}/${app_exe}" 2>&1 | tee -a build/xcodebuild.log

if [ "${fail}" -ne 0 ]; then
  echo "::error::ad-hoc signing failed; see build/xcodebuild.log"
  tail -n 60 build/xcodebuild.log
  exit 1
fi

# Verify signature structure (warning only: ldid ad-hoc signatures
# with restricted entitlements may trip strict verification, the
# hard gate is the entitlements check below).
codesign --verify --deep --strict --verbose=2 "${APP_PATH}" 2>&1 | tee -a build/xcodebuild.log
verify_status="${PIPESTATUS[0]}"
if [ "${verify_status}" -ne 0 ]; then
  echo "::warning::codesign --verify exited ${verify_status} after ldid pass"
fi

# Hard gate: packet-tunnel-provider must be embedded in both the
# app and the appex, otherwise re-signing drops the VPN entitlement.
# Gate on "ldid -e" (reads the entitlements slot directly, same as
# re-signing tools do). codesign -d output is logged and annotated
# for diagnosis only: on build 13 it reported nothing for ldid
# signatures even though the gate was the only failure.
check_entitlements() {
  # $1 = bundle path
  exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${1}/Info.plist")"
  echo "----- ${1} entitlements (ldid -e) -----"
  "${LDID}" -e "${1}/${exe}" 2>&1 | tee -a build/xcodebuild.log
  echo "----- ${1} entitlements (codesign -d) -----"
  codesign -d --entitlements :- "${1}" 2>&1 | tee -a build/xcodebuild.log
  cs_out="$(codesign -d --entitlements :- "${1}" 2>&1 | head -c 400 | tr '\n' ' ')"
  echo "::notice::codesign -d entitlements for ${1}: ${cs_out}"
  if "${LDID}" -e "${1}/${exe}" 2>/dev/null | grep -q "packet-tunnel-provider"; then
    echo "entitlements OK: ${1}"
  else
    echo "::error::packet-tunnel-provider not embedded in ${1}"
    return 1
  fi
}

ent_fail=0
check_entitlements "${APP_PATH}" || ent_fail=1
for appex in "${APP_PATH}/PlugIns/"*.appex; do
  [ -d "${appex}" ] || continue
  check_entitlements "${appex}" || ent_fail=1
done
if [ "${ent_fail}" -ne 0 ]; then
  echo "::error::entitlements embedding failed; IPA would lose VPN permission on re-sign"
  exit 1
fi

echo "::notice::ad-hoc signing done with embedded entitlements; IPA is ready for re-signing"
