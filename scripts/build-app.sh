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
# Entitlements history: builds 12-16 shipped empty entitlements
# because XcodeGen rewrote the .entitlements files as empty plists
# (project.yml had no properties); it was never proven that ad-hoc
# codesign strips restricted entitlements. Build 17 embedded the
# entitlements by rewriting the superblob with
# scripts/embed-entitlements.py (dropping the DER slot); hashes all
# verified locally, but a third-party signing tool still rejected
# it as "CodeDirectory does not match Mach-O / sealed resource
# missing". So prefer a pure Apple codesign ad-hoc signature with
# the (now correct) entitlements files, and use embed-entitlements
# only as a fallback if the codesign -d gate shows the restricted
# entitlement really was stripped. The build fails if
# packet-tunnel-provider is not readable via codesign -d at the end.
#
# Libbox.framework from gomobile uses the macOS versioned layout
# (Versions/A + symlinks), which some iOS re-signing tools mishandle
# as a missing sealed resource. Flatten it to the standard iOS
# layout (binary + Info.plist at framework root) before signing;
# @rpath/Libbox.framework/Libbox still resolves.
#
# On failure surface real error lines as GitHub Actions ::error::
# annotations so they are readable via the public check-runs
# annotations API without downloading artifacts.
# NOTE: macOS bash 3.2 + set -u mangles non-ASCII text adjacent to
# variables; keep messages ASCII and brace every variable expansion.
set -uo pipefail

mkdir -p build
: > build/xcodebuild.log

# XcodeGen regenerates .entitlements files from project.yml; with no
# properties it writes an EMPTY plist over the repo file (root cause
# of builds 12-16: entitlements empty in CI, fine locally). project.yml
# now carries properties, but self-heal here too: if either file lost
# packet-tunnel-provider, rewrite the canonical XML before building.
ensure_entitlements() {
  # $1 = entitlements file path
  if [ -f "${1}" ] && grep -q "packet-tunnel-provider" "${1}"; then
    return 0
  fi
  echo "::warning::${1} missing packet-tunnel-provider (XcodeGen overwrite?); rewriting canonical entitlements"
  cat > "${1}" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.developer.networking.networkextension</key>
	<array>
		<string>packet-tunnel-provider</string>
	</array>
	<key>com.apple.security.application-groups</key>
	<array>
		<string>group.cn.teweikj.teweirocket</string>
	</array>
</dict>
</plist>
EOF
}
ensure_entitlements "TeweiRocket/TeweiRocket.entitlements"
ensure_entitlements "PacketTunnel/PacketTunnel.entitlements"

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

embed_entitlements() {
  # $1 = binary path, $2 = entitlements file. Surface the real
  # script error as an ::error:: annotation (build 15 failed with
  # only a generic message; the log artifact needs auth to read).
  out="$(python3 scripts/embed-entitlements.py "${1}" "${2}" 2>&1)"
  rc=$?
  printf '%s\n' "${out}" | tee -a build/xcodebuild.log
  if [ "${rc}" -ne 0 ]; then
    esc=$(printf '%s' "${out}" | tr '\n' ' ' | sed 's/%/%25/g' | head -c 500)
    echo "::error::embed-entitlements failed for ${1}: ${esc}"
    return 1
  fi
  return 0
}

fail=0

# 0. Flatten versioned frameworks (Libbox) to iOS layout.
for fw in "${APP_PATH}/Frameworks/"*.framework; do
  [ -d "${fw}/Versions/A" ] || continue
  fw_name="$(basename "${fw}" .framework)"
  echo "flatten framework: ${fw}"
  cp "${fw}/Versions/A/${fw_name}" "${fw}/${fw_name}.flat" || fail=1
  if [ -f "${fw}/Versions/A/Resources/Info.plist" ]; then
    cp "${fw}/Versions/A/Resources/Info.plist" "${fw}/Info.plist.flat" || fail=1
  fi
  rm -rf "${fw}/Versions" "${fw}/${fw_name}" "${fw}/Resources" "${fw}/_CodeSignature"
  mv "${fw}/${fw_name}.flat" "${fw}/${fw_name}" || fail=1
  if [ -f "${fw}/Info.plist.flat" ]; then
    mv "${fw}/Info.plist.flat" "${fw}/Info.plist" || fail=1
  fi
done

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

# 3. Main app, sealing everything inside.
echo "codesign app: ${APP_PATH}"
sign_bundle "${APP_PATH}" "TeweiRocket/TeweiRocket.entitlements" || fail=1

if [ "${fail}" -ne 0 ]; then
  echo "::error::ad-hoc signing failed; see build/xcodebuild.log"
  tail -n 60 build/xcodebuild.log
  exit 1
fi

# Hard gate helper: packet-tunnel-provider must be readable via
# codesign -d (Apple's own reader; re-signing tools parse the same
# slot 5) in both the app and the appex.
check_entitlements() {
  # $1 = bundle path
  echo "----- ${1} entitlements (codesign -d) -----"
  codesign -d --entitlements :- "${1}" 2>&1 | tee -a build/xcodebuild.log
  cs_out="$(codesign -d --entitlements :- "${1}" 2>&1 | head -c 600 | tr '\n' ' ')"
  echo "::notice::codesign -d entitlements for ${1}: ${cs_out}"
  if codesign -d --entitlements :- "${1}" 2>/dev/null | grep -q "packet-tunnel-provider"; then
    echo "entitlements OK: ${1}"
    return 0
  fi
  echo "::warning::packet-tunnel-provider not embedded in ${1}"
  return 1
}

check_all_entitlements() {
  ent_fail=0
  check_entitlements "${APP_PATH}" || ent_fail=1
  for appex in "${APP_PATH}/PlugIns/"*.appex; do
    [ -d "${appex}" ] || continue
    check_entitlements "${appex}" || ent_fail=1
  done
  return "${ent_fail}"
}

if check_all_entitlements; then
  echo "::notice::pure codesign ad-hoc signature carries entitlements; no embed needed"
else
  # Fallback: codesign really stripped the restricted entitlement.
  # Rewrite slot 5 with embed-entitlements.py (appex first, then
  # re-seal the app, then embed the main binary), then re-check.
  echo "::notice::codesign stripped entitlements; falling back to embed-entitlements.py"
  fail=0
  for appex in "${APP_PATH}/PlugIns/"*.appex; do
    [ -d "${appex}" ] || continue
    name="$(basename "${appex}" .appex)"
    ent="${name}/${name}.entitlements"
    exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${appex}/Info.plist")"
    echo "embed entitlements into appex binary: ${appex}/${exe}"
    embed_entitlements "${appex}/${exe}" "${ent}" || fail=1
  done
  echo "re-codesign app to seal appex CDHash: ${APP_PATH}"
  sign_bundle "${APP_PATH}" "TeweiRocket/TeweiRocket.entitlements" || fail=1
  app_exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${APP_PATH}/Info.plist")"
  echo "embed entitlements into app binary: ${APP_PATH}/${app_exe}"
  embed_entitlements "${APP_PATH}/${app_exe}" "TeweiRocket/TeweiRocket.entitlements" || fail=1
  if [ "${fail}" -ne 0 ]; then
    echo "::error::entitlements embed fallback failed; see build/xcodebuild.log"
    tail -n 60 build/xcodebuild.log
    exit 1
  fi
  if ! check_all_entitlements; then
    echo "::error::entitlements embedding failed; IPA would lose VPN permission on re-sign"
    exit 1
  fi
fi

# Verify signature structure (warning only: ad-hoc signatures with
# restricted entitlements may trip strict verification; the hard
# gate is the entitlements check above).
codesign --verify --deep --strict --verbose=2 "${APP_PATH}" 2>&1 | tee -a build/xcodebuild.log
verify_status="${PIPESTATUS[0]}"
if [ "${verify_status}" -ne 0 ]; then
  echo "::warning::codesign --verify exited ${verify_status}"
else
  echo "::notice::codesign --verify --deep --strict passed"
fi

echo "::notice::ad-hoc signing done with embedded entitlements; IPA is ready for re-signing"
