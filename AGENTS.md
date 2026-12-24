# Set up T3 Approve

Work on the Mac where the user reads T3 Code. Keep private keys, passwords and biometric actions with the user. Never collect passwords in chat, record enrollment, automate approval or commit local configuration.

1. Confirm macOS, enrolled Touch ID, Secure Enclave support and a logged-in GUI session. Check `xcode-select -p` and `swiftc --version`. Identify the T3 checkout and origin, target accounts, reachable DNS names, SSH identities and preferred default. Confirm Remote Login and sudo access on the targets.
2. Copy `config.example.json` to `config.json` if absent. Use unique lowercase IDs, distinct display names, explicit user@host logins and exactly one default. The identity defaults to `~/.ssh/id_ed25519`. Keep only required origins, with no paths or trailing slash. Use HTTPS for non-loopback web clients.
3. For each destination set `host`, `login` and `key` to its hostname, full login and expanded identity path. Collect candidate keys with `ssh-keyscan -t ed25519 "$host"`. Compare the SHA256 fingerprint from `ssh-keyscan -t ed25519 "$host" | ssh-keygen -lf -` against `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` on the target via an independently trusted channel. Verify the **actual saved lines** with `ssh-keygen -lf known_hosts` before connecting. Follow `known_hosts.example` and retain only verified lines. Stop on any mismatch.
4. Verify each key with the same restrictions as the app. Do not weaken pinning or remove a key passphrase to make this work.

   ```sh
   ssh -F /dev/null -T -oBatchMode=yes -oIdentitiesOnly=yes -oIdentityAgent=none \
     -oStrictHostKeyChecking=yes -oGlobalKnownHostsFile=/dev/null \
     -oUserKnownHostsFile=known_hosts -i "$key" "$login" /usr/bin/id -un
   ```

5. Run the offline checks from this directory.

   ```sh
   work=$(mktemp -d)
   swiftc -O src/*.swift -o "$work/helper" &&
     swiftc src/Config.swift src/Request.swift tests/main.swift -o "$work/tests" &&
     "$work/tests"
   rm -f "$work/helper" "$work/tests"
   rmdir "$work"
   ```

6. Check `security find-identity -v -p codesigning`. The installer automatically selects a single Developer ID Application or Apple Development identity. If ambiguous, export `SIGN_IDENTITY` with its exact name or certificate hash. If missing, help the user set up signing in Xcode. This installer requires a real certificate and rejects ad hoc signing. Compilation alone cannot verify biometric key use.
7. For an authorized install, run `bash install.sh` as the GUI user. It signs the app in `~/Applications` and registers a login agent under `~/Library/LaunchAgents`. Keep `BUNDLE_ID` stable (default `com.t3approve.helper`). Reinstall after changing pins or config. Verify the signature with `codesign --verify --strict "$HOME/Applications/T3 Approve.app"` and check `lsof -nP -iTCP:49583 -sTCP:LISTEN` for the helper on IPv4 loopback only.
8. Follow [the patch guide](t3code/README.md). Keep IDs, names and default synchronized. Verify frontend tests with mocked fetch before live use.
9. Ask the user to choose **Set up or test** for each Mac in the fingerprint menu. They verify the login and `sudo /usr/bin/id -u`, enter that target’s password privately and use Touch ID. Expect exit 0 and output 0. Let them test the same command from chat. Report any unverified steps.

To uninstall, have the user forget each target first. Run `launchctl bootout "gui/$(id -u)/${BUNDLE_ID:-com.t3approve.helper}"`, move the matching plist and app to Trash, and revert only the frontend changes made for this integration.
