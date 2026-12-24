# Add the fingerprint button

Use a clean branch of [pingdotgg/t3code](https://github.com/pingdotgg/t3code). Set `PATCH` to the absolute path of [touch-id-remote-sudo.patch](touch-id-remote-sudo.patch) and run from the T3 Code root.

```sh
git apply --check "$PATCH" && git apply "$PATCH"
```

The patch was checked against the source tree at `f618713a2d`. If upstream has moved, port the three changes under `apps/web/src/components/` by hand.

- `chat/touchId.ts` matches simple commands and posts them to loopback. Edit `targets` and `defaultTarget` at the top to match your helper IDs and names. Keep SSH details out of the frontend.
- `chat/MarkdownCodeBlock.tsx` adds the macOS fingerprint button next to Run. Keep the normal terminal action independent.
- `ChatMarkdown.browser.test.tsx` mocks fetch and checks routing, labels, unsafe syntax and mobile behavior. Update example targets and labels if you customize the map.

Run the checkout’s web type checks and browser test for ChatMarkdown, then rebuild and restart the frontend you use. Check that its exact origin is allowed in the helper. The native parser and dialog remain authoritative.
