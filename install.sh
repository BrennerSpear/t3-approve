#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
fail() { echo "$*" >&2; exit 1; }
[[ -s config.json && -s known_hosts ]] || fail "Create config.json and known_hosts first. See config.example.json, known_hosts.example and AGENTS.md."
id=${BUNDLE_ID:-com.t3approve.helper}
[[ "$id" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || fail "Invalid BUNDLE_ID"
identity=${SIGN_IDENTITY:-}
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning | awk '/"(Developer ID Application|Apple Development):/ {print $2}')
  [[ -n "$identity" && "$identity" != *$'\n'* ]] || fail "Set SIGN_IDENTITY to one valid Apple Development or Developer ID Application certificate name or hash."
fi
[[ "$identity" != "-" ]] || fail "Use a signing certificate."

app="$HOME/Applications/T3 Approve.app"
plist="$HOME/Library/LaunchAgents/$id.plist"
domain="gui/$(id -u)"
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
dir=$(mktemp -d /tmp/t3-approve.XXXXXXXX)
stage="$dir/T3 Approve.app"
cleanup() {
  rm -f "$dir/main.swift" "$dir/check" "$dir/agent.plist"
  if [[ -d "$stage" ]]; then mv "$stage" "$HOME/.Trash/T3 Approve-$(uuidgen).app"; fi
  rmdir "$dir" || echo "Check staging directory for previous app: $dir" >&2
}
trap cleanup EXIT
mkdir -p "$stage/Contents/"{MacOS,Resources}
cp config.json known_hosts "$stage/Contents/Resources/"
pins="$stage/Contents/Resources/known_hosts"
if grep -q '<BASE64_' "$pins"; then fail "Replace example pins with verified SSH host keys."; fi
ssh-keygen -lf "$pins" >/dev/null || fail "Check the SSH host keys in known_hosts."
awk '
  !NF || $1 ~ /^#/ { next }
  $1 ~ /^@|[*?]/ || $2 != "ssh-ed25519" || NF < 3 { exit 1 }
' "$pins" || fail "Use only exact ssh-ed25519 host pins without markers or wildcards."
cat > "$dir/main.swift" <<'SWIFT'
import Foundation
do {
    let config = try Config(data: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
    for target in config.targets {
        guard FileManager.default.isReadableFile(atPath: target.identityPath) else {
            throw Failure("Missing SSH identity for " + target.id)
        }
        print(target.login.split(separator: "@")[1])
    }
} catch {
    FileHandle.standardError.write(Data("Check config.json: \(error)\n".utf8))
    exit(1)
}
SWIFT
swiftc src/Config.swift "$dir/main.swift" -o "$dir/check"
hosts=$("$dir/check" "$stage/Contents/Resources/config.json")
while IFS= read -r host; do
  # -F alone also matches lines whose key cannot be decoded.
  ssh-keygen -F "$host" -f "$pins" -l >/dev/null || fail "Missing or invalid SSH host key for $host."
done <<< "$hosts"
info="$stage/Contents/Info.plist"
plutil -create xml1 "$info"
plutil -insert CFBundleIdentifier -string "$id" "$info"
plutil -insert CFBundleExecutable -string T3Approve "$info"
plutil -insert CFBundleName -string "T3 Approve" "$info"
plutil -insert CFBundlePackageType -string APPL "$info"
plutil -insert CFBundleVersion -string 1 "$info"
plutil -insert LSUIElement -bool YES "$info"
agent="$dir/agent.plist"
plutil -create xml1 "$agent"
plutil -insert Label -string "$id" "$agent"
plutil -insert ProgramArguments -array "$agent"
plutil -insert ProgramArguments.0 -string "$app/Contents/MacOS/T3Approve" "$agent"
plutil -insert RunAtLoad -bool YES "$agent"
swiftc -O src/*.swift -o "$stage/Contents/MacOS/T3Approve"
codesign --options runtime --timestamp=none -s "$identity" "$stage"
codesign --verify --strict -R='anchor apple generic' "$stage"
if [[ -e "$app" ]]; then
  [[ $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == "$id" ]] || fail "Existing app has a different bundle ID."
fi
if [[ -e "$plist" ]]; then
  [[ $(plutil -extract ProgramArguments.0 raw "$plist") == "$app/Contents/MacOS/T3Approve" ]] || fail "LaunchAgent already belongs to another app."
fi
if launchctl print "$domain/$id" >/dev/null 2>&1; then
  [[ -f "$plist" ]] || fail "Another service uses this label."
  launchctl bootout "$domain/$id"
  for ((i=0; i<50; i++)); do
    launchctl print "$domain/$id" >/dev/null 2>&1 || break
    sleep 0.1
  done
  if launchctl print "$domain/$id" >/dev/null 2>&1; then fail "Timed out waiting for $id to stop."; fi
fi
if [[ -e "$app" ]]; then mv "$app" "$dir/previous.app"; fi
mv "$stage" "$app"
mv "$agent" "$plist"
launchctl bootstrap "$domain" "$plist"
launchctl print "$domain/$id" >/dev/null
if [[ -e "$dir/previous.app" ]]; then
  mv "$dir/previous.app" "$HOME/.Trash/T3 Approve-$(uuidgen).app"
fi
echo "Open the fingerprint menu to set up each Mac."
