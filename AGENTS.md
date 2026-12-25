# Set up T3 Approve

Run these steps on the Mac where the user opens T3 Code. Never print private key contents, ask for passwords in chat, record or automate enrollment/Touch ID dialogs, or commit `config.json` or `known_hosts`.

1. Confirm macOS 13+ in a logged-in GUI session with Touch ID enrolled, `xcode-select -p`, and `swiftc --version`. Inspect local T3 checkouts and non-secret SSH config (`~/.ssh/config` and public keys in `~/.ssh/`) first, then ask the user which target Macs to enroll, which one should handle plain `sudo`, confirm their `user@host` logins, and ask where they open T3 Code (desktop app → `t3code://app`, or their browser URL). Confirm Remote Login and `sudo` access on each target (and ensure any first-use `sudo` lecture has already been cleared once).
2. Copy `config.example.json` to `config.json` if absent. Use unique lowercase `id` values, distinct `name` labels, explicit `user@host` `login` strings, and `default: true` on exactly one target (`identityFile` defaults to `~/.ssh/id_ed25519`). List only required origins in `allowedOrigins`, with no paths or trailing slash, and require HTTPS for non-loopback web origins.
3. For each target, set shell variables `host`, `login`, and `key` (expanded key path). Fetch candidate keys with `ssh-keyscan -t ed25519 "$host"` and compare `ssh-keyscan -t ed25519 "$host" | ssh-keygen -lf -` against `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` on the target over an independently trusted channel (such as a local terminal on that Mac, an already-pinned SSH session, or user-confirmed fingerprint). Follow `known_hosts.example`, save only verified lines to `known_hosts`, and verify the saved file with `ssh-keygen -lf known_hosts` before connecting. Stop on any mismatch.
4. Test each SSH key under the exact restrictions the helper uses. Do not weaken host pinning or strip a passphrase from an existing key to make this pass.

   ```sh
   ssh -F /dev/null -T -oBatchMode=yes -oIdentitiesOnly=yes -oIdentityAgent=none \
     -oStrictHostKeyChecking=yes -oGlobalKnownHostsFile=/dev/null \
     -oUserKnownHostsFile=known_hosts -i "$key" "$login" /usr/bin/id -un
   ```

5. Run the offline build and parser/config tests from this directory (preserving the exit status):

   ```sh
   work=$(mktemp -d)
   rc=0
   swiftc -O src/*.swift -o "$work/helper" &&
     swiftc src/Config.swift src/Request.swift src/Vault.swift src/Runner.swift tests/main.swift -o "$work/tests" &&
     "$work/tests" || rc=$?
   rm -f "$work/helper" "$work/tests"
   rmdir "$work"
   exit "$rc"
   ```

6. Check `security find-identity -v -p codesigning`. `install.sh` auto-selects a single `Developer ID Application` or `Apple Development` certificate; if multiple exist, export `SIGN_IDENTITY` with the chosen certificate hash or exact name, and if none exist, help the user add signing in Xcode. `install.sh` requires a real Apple certificate and rejects ad-hoc signing (`-`) because macOS blocks ad-hoc binaries from Touch ID–gated Secure Enclave keys (compiling alone does not test this).
7. Once the user confirms, run `bash install.sh` as the logged-in GUI user. It installs the signed app to `~/Applications/T3 Approve.app` and loads a LaunchAgent in `~/Library/LaunchAgents`. Keep `BUNDLE_ID` stable (default `com.t3approve.helper`) and re-run `install.sh` after changing `config.json` or `known_hosts`. Verify the signature with `codesign --verify --strict "$HOME/Applications/T3 Approve.app"` and confirm `lsof -nP -iTCP:49583 -sTCP:LISTEN` binds to IPv4 loopback (`127.0.0.1`) only.
8. Patch T3 Code following [t3code/README.md](t3code/README.md), matching `targets` and `defaultTarget` in `touchId.ts` to `config.json`, and pass the web typecheck and `ChatMarkdown` browser test before restarting the frontend.
9. Have the user click the menu bar fingerprint icon and run **Set up or test \<Mac\>…** for each target to confirm the login and `sudo /usr/bin/id -u`, enter that Mac’s password privately, and approve with Touch ID (expect `Exit 0` and `0`). Then have them test the fingerprint button on a `sudo` block in T3 Code chat. Report any unverified steps.

To uninstall, have the user click **Forget \<Mac\>…** for each Mac in the menu bar icon first. Then run `launchctl bootout "gui/$(id -u)/${BUNDLE_ID:-com.t3approve.helper}"`, move the LaunchAgent plist and `~/Applications/T3 Approve.app` to Trash, and revert the three patched frontend files.
