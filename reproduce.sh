#!/usr/bin/env bash
# Configures ReproducerApp's Android build (./gradlew :app:assembleDebug --dry-run) twice: once over a hoisted
# install (yarn install), then over Bun's isolated install (bun install --linker isolated), where the app's
# node_modules/@react-navigation/native is a link into Bun's store.
# Exit 1 while the first passes and the second stops creating :react-navigation_native:copyMaterialFonts,
# 0 once both pass, 2 when another step fails.
set -u

gradle_minutes="${GRADLE_MINUTES:-20}"

native_path() {
  if command -v cygpath > /dev/null; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

fail_step() {
  echo "step failed: $1"
  exit 2
}

# $1: the log file. Returns gradlew's status, 124 when the bound ends it.
configure() {
  (cd "${app}/android" && timeout --kill-after=60 "$((gradle_minutes * 60))" ./gradlew --no-daemon :app:assembleDebug --dry-run > "$1" 2>&1)
}

here="$(cd "$(dirname "$0")" && pwd)" || fail_step "locating the reproducer"
app="${here}/ReproducerApp"

system="$(uname -sm)"
node_version="$(node --version 2>&1)" || fail_step "node --version: ${node_version}"
bun_version="$(bun --version 2>&1)" || fail_step "bun --version: ${bun_version}"
java_version="$(java -version 2>&1)" || fail_step "java -version: ${java_version}"
echo "${system}, node ${node_version}, bun ${bun_version}, ${java_version%%$'\n'*}"

hoisted_log="${here}/configure-hoisted.log"
isolated_log="${here}/configure-isolated.log"

echo "== yarn install --frozen-lockfile, then ./gradlew :app:assembleDebug --dry-run"
install_output="$(cd "${app}" && yarn install --frozen-lockfile --non-interactive 2>&1)" ||
  { printf '%s\n' "${install_output}" | tail -n 20; fail_step "yarn install"; }
versions="$(cd "${app}" && node -p "'react-native ' + require('react-native/package.json').version + ', @react-navigation/native ' + require('@react-navigation/native/package.json').version" 2>&1)" ||
  fail_step "reading versions: ${versions}"
echo "${versions}"
configure "${hoisted_log}"
hoisted=$?
tail -n 2 "${hoisted_log}"

echo "== bun install --linker isolated, then ./gradlew :app:assembleDebug --dry-run"
rm -rf "${app}/node_modules" || fail_step "removing the hoisted node_modules"
install_output="$(cd "${app}" && bun install --linker isolated 2>&1)" ||
  { printf '%s\n' "${install_output}" | tail -n 20; fail_step "bun install --linker isolated"; }
link="$(cd "${app}" && node -e "const fs = require('fs'); const p = 'node_modules/@react-navigation/native'; console.log(p + (fs.lstatSync(p).isSymbolicLink() ? ' -> ' + fs.readlinkSync(p) : ' is a folder'))" 2>&1)" ||
  fail_step "reading the link: ${link}"
echo "${link}"
beside="$(cd "${app}" && node -e "const fs = require('fs'); console.log('node_modules/@react-navigation/material-symbols: ' + (fs.existsSync('node_modules/@react-navigation/material-symbols') ? 'present' : 'absent'))" 2>&1)" ||
  fail_step "reading the app's node_modules: ${beside}"
echo "${beside}"
configure "${isolated_log}"
isolated=$?
failure="$(grep -E "Build file .*build.gradle' line|What went wrong|Could not create task|finished with non-zero exit value|Cannot find module" "${isolated_log}")"
# Paths print relative to the reproducer's folder, in either separator.
here_native="$(native_path "${here}")" || fail_step "naming the reproducer's folder"
failure="${failure//"${here_native}/"/}"
failure="${failure//"${here_native//\//\\}\\"/}"
[[ -z "${failure}" ]] || awk '!seen[$0]++ && shown++ < 8' <<< "${failure}"
tail -n 2 "${isolated_log}"

if ((hoisted == 124 || isolated == 124)); then
  echo "SUMMARY: a Gradle run went past ${gradle_minutes} minutes, so the run cannot tell"; exit 2
fi
if ((hoisted != 0)); then
  tail -n 30 "${hoisted_log}"
  echo "SUMMARY: the hoisted install's configuration fails, so the run cannot tell"; exit 2
fi
if ((isolated == 0)); then
  echo "SUMMARY: both configurations pass; exit 0"; exit 0
fi
if grep -q "Could not create task ':react-navigation_native:copyMaterialFonts'" "${isolated_log}"; then
  echo "SUMMARY: over Bun's isolated install, Gradle cannot create :react-navigation_native:copyMaterialFonts; exit 1"; exit 1
fi
echo "SUMMARY: the isolated install's configuration fails another way, so the run cannot tell"; exit 2
