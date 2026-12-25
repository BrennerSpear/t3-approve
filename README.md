# T3 Approve

Approve simple remote `sudo` commands in T3 Code with Touch ID on your Mac.

Click the fingerprint button left of **Run in terminal**, verify the destination Mac and command in a native macOS window, and touch the sensor. T3 Approve decrypts that Mac’s saved password using a Touch ID–protected Secure Enclave key, checks the Mac’s SSH host key, connects straight over SSH, and shows the exit status and output in a local window. Your password is never read by agents or T3 Code, and command output never goes back to T3.

Want to set this up? Copy this repo URL and give it to your coding agent.

![T3 Code sends only command text to the local Mac for review and Touch ID approval. T3 Approve connects directly to the destination Mac over SSH.](docs/architecture.png)

## What it looks like

Simple `sudo` code blocks in T3 Code get a fingerprint button directly to the left of **Run in terminal**. Commands with pipes, redirects, or shell expansion keep only **Run in terminal**.

![Illustration of a T3 Code chat message showing the fingerprint button next to Run in terminal on a simple sudo block, and no fingerprint button on a piped command](docs/t3-chat-button.png)

The first time you approve a command for a Mac, T3 Approve shows the target login and exact command (`Cancel` is the Return-key default), then asks for that Mac’s password once to encrypt it on local disk under a Touch ID–protected Secure Enclave key (never synced to iCloud):

![Illustration of first-time approval: review target login and command, then enter that Mac's password once to encrypt it locally with Touch ID](docs/first-time-setup.png)

Every time after that, you confirm the command, touch the sensor, and see the result in a local window—no password prompt and no terminal:

![Illustration of subsequent approval: confirm target login and command, touch Touch ID to unlock the saved password, and view exit status and output locally](docs/subsequent-touch-id.png)

## Setup

Your agent will follow [AGENTS.md](AGENTS.md) and ask which Macs you want to enroll, which one should handle plain `sudo`, and where you open T3 Code. It will verify SSH reachability, pin each Mac’s SSH host key out-of-band, build and sign the menu bar app, and [patch your T3 Code checkout](t3code/README.md). You type each Mac’s password once into the dialog opened from **Set up or test \<Mac\>…** in the menu bar. Passwords never enter chat or T3 Code.

You need macOS 13+ on a Mac with Touch ID, Xcode command-line tools (`swiftc`), a passphrase-free SSH key on disk (the helper disables `ssh-agent`), target accounts with Remote Login and `sudo` access (with any first-time `sudo` lecture already cleared once), and an **Apple Development** or **Developer ID Application** signing certificate (macOS blocks ad-hoc-signed binaries from Touch ID–protected Secure Enclave keys).

Plain `sudo` commands (like `sudo id -u`) route to your default Mac; `ssh <target> sudo ...` commands (like `ssh studio sudo id -u` in `config.example.json`) route to that named Mac. Each runs in a fresh non-interactive SSH session without a terminal. A working test returns `Exit 0` and `0`. If a command hangs, use **Cancel running command** in the menu bar icon.

## What you trust

- T3 Approve listens on `127.0.0.1:49583` and checks `Origin` plus `X-T3-Approve: 1` to block random browser tabs. Any local process on your Mac can forge HTTP headers to pop a prompt, so the native review dialog (`Cancel` as default) and Touch ID remain the real gate. Same-user local compromise of your Mac is outside this threat model.
- The command parser blocks pipes, redirects, quotes, shell expansion (including leading `=` tokens), `sudo` flags, and relative paths outside eight built-in system tools (`id`, `whoami`, `ls`, `launchctl`, `pmset`, `defaults`, `softwareupdate`, `systemsetup`), and single-quotes every word over SSH. Any explicit absolute path (`/usr/bin/python3`, a local script, etc.) can still run arbitrary code as root, and files on disk can change after you read the prompt. Check the resolved login and command before touching the sensor.
- Each target Mac gets its own Secure Enclave P-256 private key bound to your current fingerprint set, deriving an AES-GCM key via ECDH and HKDF. Encrypted records stay on disk in `~/Library/Application Support/T3 Approve/` (`0700`) and never sync to iCloud.
- **The target Mac receives its own password over SSH.** The helper verifies the bundled `ed25519` host key, runs `sudo -kS` with a fresh per-run UUID prompt marker, and writes the password only if that exact marker arrives first with zero banner bytes (so a first-use `sudo` lecture or MOTD fails closed cleanly). A compromised target Mac can capture its own password.
- Neither agents nor T3 Code ever see your password or command output: the frontend posts the raw command string to loopback and receives only an empty `202 Accepted` (queued for review) or `409 Conflict` (another prompt or command is active). T3 Approve zeroes its mutable password buffers right after SSH handoff, though macOS UI frameworks may briefly retain copies during initial enrollment.

If you mistype a password, change a target Mac’s password, or add/remove a fingerprint on your Mac, click **Forget \<Mac\>…** in the menu bar icon and set that Mac up again.

*T3 Approve is an independent helper and is not affiliated with T3 Tools Inc.*
