# Add the fingerprint button

From a clean branch of [pingdotgg/t3code](https://github.com/pingdotgg/t3code), set `PATCH` to the path of [touch-id-remote-sudo.patch](touch-id-remote-sudo.patch) and apply it:

```sh
git apply --check "$PATCH" && git apply "$PATCH"
```

Built against `pingdotgg/t3code` commit `f618713a2d`. If upstream has moved, port these three files under `apps/web/src/components/`:

- `chat/touchId.ts` — detects simple `sudo` and `ssh <target> sudo` commands and `POST`s the raw command text to `http://127.0.0.1:49583/approve`. Edit `targets` and `defaultTarget` to match `config.json` (only IDs and display names live here; logins and SSH keys stay in the native helper).
- `chat/MarkdownCodeBlock.tsx` — renders the fingerprint button left of **Run in terminal** on macOS desktop while leaving **Run in terminal** as the only action for pipes, redirects, and interactive shells.
- `ChatMarkdown.browser.test.tsx` — mocks `fetch` to cover target routing, button labels, rejected shell syntax, and mobile hiding. Update expected target names if you customized `targets`.

Run the web typecheck and `ChatMarkdown` browser test, confirm your frontend’s exact origin (`t3code://app` or web URL) is listed in `config.json`’s `allowedOrigins`, then rebuild and restart T3 Code. The frontend check only controls button visibility; T3 Approve re-parses every command natively before showing the Touch ID prompt.
