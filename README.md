# T3 Approve

Approve simple remote `sudo` commands in T3 Code with Touch ID on your Mac.

Click the fingerprint button left of **Run**, verify the destination Mac and command in a native macOS window, and touch the sensor. T3 Approve decrypts that Mac's saved password via the Secure Enclave, sends it directly over pinned SSH, and shows the exit status and output in a local window. T3 Code sees neither your password nor the output.

Want to set this up? Copy this repo URL and give it to your coding agent.

![T3 Code sends only command text to the local Mac for review and Touch ID approval. T3 Approve connects directly to the destination Mac over pinned SSH.](docs/architecture.png)

## What it looks like

Simple `sudo` code blocks in T3 Code get a fingerprint button directly to the left of **Run in terminal**. Commands with pipes, redirects, or shell expansion stay on the regular terminal button.

![T3 Code chat message showing the fingerprint button next to Run in terminal on a simple sudo block, and no fingerprint button on a piped command](docs/t3-chat-button.png)

The first time you approve a command for a Mac, T3 Approve shows the destination login and exact command, then asks for that Mac’s password once to encrypt and store it in your Secure Enclave (never synced to iCloud):

![First-time approval flow: review destination and command, then enter that Mac's password once to encrypt it with Touch ID](docs/first-time-setup.png)

Every time after that, you confirm the command, tap Touch ID, and see the result in a local window—no password prompt and no terminal:

![Subsequent approval flow: confirm host and command, tap Touch ID to unlock the local vault, and view exit status and output locally](docs/subsequent-touch-id.png)

## Setup

Your agent will follow [AGENTS.md](AGENTS.md) and ask which Macs you want to enroll, which one should handle plain `sudo`, and where you open T3 Code. It will verify SSH reachability, pin each Mac's host key out-of-band, build and sign the menu bar app, and [patch your T3 Code checkout](t3code/README.md). You type each Mac's password once into the menu bar app's **Set up or test** dialog. Passwords never enter chat or T3 Code.

You need a Mac with Touch ID, Xcode command-line tools (`swiftc`), a passphrase-free SSH key on disk (the helper disables `ssh-agent`), target accounts with Remote Login and `sudo` access, and an **Apple Development** or **Developer ID Application** signing certificate (macOS blocks ad-hoc-signed binaries from Touch ID–protected Secure Enclave keys).

Plain `sudo` commands (like `sudo id -u`) route to your default Mac; `ssh <target> sudo ...` commands (like `ssh studio sudo id -u` in `config.example.json`) route to that named Mac. Each runs in a fresh non-interactive SSH session without a terminal. A working test returns `Exit 0` and `0`.

## What you trust

- T3 Approve listens on `127.0.0.1:49583` and checks `Origin` plus `X-T3-Approve: 1` to block random browser tabs. Any local process on your Mac can forge HTTP headers to pop a prompt, so the native review dialog and Touch ID remain the real gate.
- The command parser blocks pipes, redirects, quotes, shell expansion, `sudo` flags, and relative paths outside eight built-in system tools (`id`, `whoami`, `ls`, `launchctl`, `pmset`, `defaults`, `softwareupdate`, `systemsetup`). Any explicit absolute path (`/usr/bin/python3`, a local script, etc.) can still run arbitrary code as root, and files on disk can change after you read the prompt. Check the resolved login and command before touching the sensor.
- Each target Mac gets its own Secure Enclave P-256 private key bound to your current fingerprint set, deriving an AES-GCM key via ECDH and HKDF. Encrypted records stay in `~/Library/Application Support/T3 Approve/` (`0700`) and never sync to iCloud.
- **The target Mac receives its own password over SSH.** The helper verifies the bundled pinned `ed25519` host key, runs `sudo -kS` with a fresh per-run UUID prompt marker, and writes the password only if that exact marker arrives first with zero banner bytes. A compromised target Mac can capture its own password.
- T3 Code sees neither your password nor command output: it posts the raw command string to loopback and receives only an empty `202 Accepted` (queued for review) or `409 Conflict` (another prompt is open). T3 Approve zeroes its mutable password buffers right after SSH handoff, though macOS UI frameworks may briefly retain copies in memory.

If you change a target Mac's password or add/remove a fingerprint on your Mac, click **Forget** in the menu bar icon and set that Mac up again.
