import AppKit
import LocalAuthentication

signal(SIGPIPE, SIG_IGN)
let config = try Config.bundled()
let app = NSApplication.shared
let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
let busyLock = NSLock()
private var busy = false

func acquire() -> Bool {
    busyLock.lock()
    defer { busyLock.unlock() }
    guard !busy else { return false }
    busy = true
    return true
}

func releaseBusy() {
    busyLock.lock()
    busy = false
    busyLock.unlock()
}

func dialog(_ title: String, _ detail: String) -> NSAlert {
    app.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.icon = NSImage(systemSymbolName: "touchid", accessibilityDescription: "T3 Approve")
    alert.messageText = title
    alert.informativeText = detail
    return alert
}

func showResult(_ target: Target, _ text: String) {
    let alert = dialog(target.name, "")
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 480, height: 215))
    let view = NSTextView(frame: scroll.bounds)
    view.isEditable = false
    view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
    view.string = text
    scroll.documentView = view
    scroll.hasVerticalScroller = true
    alert.accessoryView = scroll
    alert.runModal()
}

func approve(_ request: Request) {
    let host = request.target
    let alert = dialog("Run as administrator on \(host.name)?",
        "\(host.login)\n\nOnly approve a command you recognize. Scripts can change before execution.")
    let label = NSTextField(wrappingLabelWithString: "sudo " + request.command)
    label.font = .monospacedSystemFont(ofSize: 14, weight: .medium)
    label.lineBreakMode = .byCharWrapping
    label.maximumNumberOfLines = 0
    label.frame.size = NSSize(width: 480, height: label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: 480, height: 2000)).height + 12)
    alert.accessoryView = label
    alert.addButton(withTitle: "Cancel")
    alert.addButton(withTitle: "Use Touch ID")
    guard alert.runModal() == .alertSecondButtonReturn else { releaseBusy(); return }
    do {
        let enrolling = !FileManager.default.fileExists(atPath: Vault.file(host).path)
        if enrolling {
            let setup = dialog("Set up \(host.name)", "Enter the login password for \(host.login). This Mac encrypts it locally with Touch ID. It won’t sync to iCloud.")
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 350, height: 26))
            setup.accessoryView = field
            setup.window.initialFirstResponder = field
            setup.addButton(withTitle: "Save and continue")
            setup.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
            guard setup.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty,
                  !field.stringValue.contains(where: { $0.isNewline }) else { releaseBusy(); return }
            var password = Data(field.stringValue.utf8)
            field.stringValue = ""
            defer { password.resetBytes(in: 0..<password.count) }
            try Vault.enroll(password, for: host)
        }
        item.button?.title = "…"
        DispatchQueue.global().async {
            let message: String, warnOnQuit: Bool
            do {
                let result = try run(request, launch: { session in
                    // Serialize launch and registration with Quit, including after a slow unlock.
                    try DispatchQueue.main.sync {
                        guard !actions.quitting else { throw Failure("Quitting.") }
                        try session.ssh.run()
                        actions.active = session
                        cancelItem.isHidden = false
                    }
                })
                warnOnQuit = result.outcome == .unconfirmed
                if enrolling, case .exit(let status) = result.outcome, status != 0 {
                    message = result.text + "\n\n(If you mistyped the password, click Forget \(host.name)… in the menu bar and try again.)"
                } else { message = result.text }
            } catch {
                message = "Stopped. " + error.localizedDescription
                warnOnQuit = false
            }
            DispatchQueue.main.async {
                actions.active = nil
                cancelItem.isHidden = true
                item.button?.title = ""
                if !actions.quitting || warnOnQuit { showResult(host, message) }
                releaseBusy()
                if actions.quitting { app.reply(toApplicationShouldTerminate: true) }
            }
        }
    } catch {
        dialog("Setup failed", error.localizedDescription).runModal()
        releaseBusy()
    }
}

func submit(_ request: Request) -> Bool {
    guard acquire() else { return false }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { approve(request) }
    return true
}

class Actions: NSObject, NSApplicationDelegate {
    var active: RunSession?
    var quitting = false

    @objc func cancelCommand() {
        active?.cancel()
        cancelItem.isHidden = true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        quitting = true
        guard active != nil else { return .terminateNow }
        cancelCommand()
        return .terminateLater
    }

    @objc func test(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? Target,
              let request = Request("ssh \(target.id) sudo /usr/bin/id -u", config: config) else { return }
        _ = submit(request)
    }
    @objc func forget(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? Target, acquire() else { return }
        defer { releaseBusy() }
        let file = Vault.file(target)
        func noPassword() { dialog("No saved password for \(target.name).", "").runModal() }
        guard FileManager.default.fileExists(atPath: file.path) else { return noPassword() }
        let alert = dialog("Forget \(target.name) password?", "You can set it up again at the next approval.")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Forget")
        if alert.runModal() == .alertSecondButtonReturn {
            do { try FileManager.default.removeItem(at: file) }
            catch CocoaError.fileNoSuchFile { noPassword() }
            catch { dialog("Couldn’t forget password", error.localizedDescription).runModal() }
        }
    }
}
let actions = Actions()
app.delegate = actions
let menu = NSMenu()
let cancelItem = menu.addItem(withTitle: "Cancel running command", action: #selector(Actions.cancelCommand), keyEquivalent: "")
cancelItem.target = actions
cancelItem.isHidden = true
item.button?.image = NSImage(systemSymbolName: "touchid", accessibilityDescription: "T3 Approve")
item.button?.toolTip = "T3 Approve"
for target in config.targets {
    for (title, action) in [("Set up or test", #selector(Actions.test)), ("Forget", #selector(Actions.forget))] {
        let entry = menu.addItem(withTitle: "\(title) \(target.name)…", action: action, keyEquivalent: "")
        entry.target = actions
        entry.representedObject = target
    }
}
menu.addItem(.separator())
menu.addItem(withTitle: "Quit T3 Approve", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
item.menu = menu
func startupFailure(_ error: Error) {
    dialog("T3 Approve couldn’t start", "127.0.0.1:49583 may already be in use. Quit any other copy of T3 Approve and try again.\n\n\(error.localizedDescription)").runModal()
    app.terminate(nil)
}

do {
    let server = try Listener(config: config, accept: submit, onFailure: startupFailure)
    withExtendedLifetime(server) { app.run() }
} catch {
    startupFailure(error)
}
