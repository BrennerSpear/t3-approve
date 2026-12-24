import AppKit
import LocalAuthentication

let config = try Config.bundled()
let app = NSApplication.shared
let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
var busy = false

func dialog(_ title: String, _ detail: String) -> NSAlert {
    app.activate(ignoringOtherApps: true)
    let alert = NSAlert()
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
    guard alert.runModal() == .alertSecondButtonReturn else { busy = false; return }
    do {
        if !FileManager.default.fileExists(atPath: Vault.file(host).path) {
            let setup = dialog("Set up \(host.name)", "Enter the login password for \(host.login). This Mac encrypts it locally with Touch ID. It won’t sync to iCloud.")
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 350, height: 26))
            setup.accessoryView = field
            setup.window.initialFirstResponder = field
            setup.addButton(withTitle: "Save and continue")
            setup.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
            guard setup.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty,
                  !field.stringValue.contains(where: { $0.isNewline }) else { busy = false; return }
            var password = Data(field.stringValue.utf8)
            field.stringValue = ""
            defer { password.resetBytes(in: 0..<password.count) }
            try Vault.enroll(password, for: host)
        }
        item.button?.title = "…"
        DispatchQueue.global().async {
            let message: String
            do { message = try run(request) }
            catch { message = "Stopped. " + error.localizedDescription }
            DispatchQueue.main.async {
                item.button?.title = ""
                showResult(host, message)
                busy = false
            }
        }
    } catch {
        dialog("Setup failed", error.localizedDescription).runModal()
        busy = false
    }
}

func submit(_ request: Request) -> Bool {
    guard !busy else { return false }
    busy = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { approve(request) }
    return true
}

class Actions: NSObject {
    @objc func test(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? Target,
              let request = Request("ssh \(target.id) sudo /usr/bin/id -u", config: config) else { return }
        _ = submit(request)
    }
    @objc func forget(_ sender: NSMenuItem) {
        guard !busy, let target = sender.representedObject as? Target else { return }
        let alert = dialog("Forget \(target.name) password?", "You can set it up again at the next approval.")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Forget")
        if alert.runModal() == .alertSecondButtonReturn {
            do { try FileManager.default.removeItem(at: Vault.file(target)) }
            catch { dialog("Couldn’t forget password", error.localizedDescription).runModal() }
        }
    }
}
let actions = Actions()
let menu = NSMenu()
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
let server = try Listener(config: config, accept: submit)
app.run()
