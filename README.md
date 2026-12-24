# T3 Approve

Want to set this up? Copy this repo URL and give it to your coding agent.

Use Touch ID on your Mac to run a single administrator command on another Mac from T3 Code. Click the fingerprint beside a command, check the destination and command in the native window, then touch the sensor. The result appears on your Mac.

![T3 Code sends a command to the local Mac for review and biometric approval. The helper connects directly to the destination over SSH.](docs/architecture.png)

## Setup

Your agent will ask which Macs you use, which one should handle plain `sudo`, and where you open T3 Code. It will check SSH access, help you verify each Mac’s identity, install the menu bar app and [patch your T3 Code checkout](t3code/README.md). You enter each password yourself in the fingerprint menu’s **Set up or test** window. Keep passwords out of chat.

You need Touch ID, a Secure Enclave, Swift build tools, an SSH key usable without prompts or an agent, and a target account with sudo access. The installer requires an Apple Development or Developer ID Application certificate. See [setup instructions](AGENTS.md).

With the example configuration, `sudo id -u` runs on the Mini and `ssh studio sudo id -u` runs on the Studio. Each runs in a fresh session without a terminal. A successful test shows exit status 0 and output 0.

## What you trust

- The helper accepts requests on `127.0.0.1:49583`. Origin checks limit browser pages. Local software can forge headers and trigger a prompt. Cancel unexpected requests.
- Read the resolved command and login before approving. The parser restricts syntax, but any absolute executable can run as root. An interpreter can execute code and a script can change after review.
- Each password is encrypted with AES-GCM using a key derived through P-256 key agreement and HKDF. The Secure Enclave private key requires the current biometric set. Encrypted records stay in `~/Library/Application Support/T3 Approve/`. The helper does no iCloud syncing.
- **The target Mac receives its own password over SSH.** The helper checks the pinned host key and waits for a fresh sudo prompt marker. A compromised destination can capture the password. Trust both Macs, the helper build and the SSH keys.
- T3 receives a request status only. Acceptance means a review was queued. The helper clears its mutable password buffers, but system frameworks may hold other copies.

The diagram shows an example deployment. Verify enrollment and remote execution on your own hardware. Use **Forget** and enroll again after password or fingerprint changes.
