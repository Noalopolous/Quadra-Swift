import AppKit
import CalcEngine

/// Answers the "Quadra: …" commands in other apps' Services menus (declared in the Info.plist that
/// `Scripts/build-app.sh` writes). On an error the selection and the clipboard are left alone,
/// and a short message floats near the top of the screen.
@MainActor
final class ServiceProvider: NSObject {
    static let shared = ServiceProvider()

    /// The settings and rates a Service calculates with.
    static var options: QuickCalc.Options {
        let d = UserDefaults.standard
        return QuickCalc.Options(
            exact: d.bool(forKey: "servicesExact"),
            angleMode: AngleMode(rawValue: d.string(forKey: "angleMode") ?? "") ?? .radians,
            decimal: Locale.current.decimalSeparator?.first == "," ? "," : ".",
            rates: CurrencyRates.shared.rates)
    }

    @objc(replaceWithAnswer:userData:error:)
    func replaceWithAnswer(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        answer(pboard, .replace, error) { pboard.clearContents(); pboard.setString($0, forType: .string) }
    }

    @objc(appendAnswer:userData:error:)
    func appendAnswer(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        answer(pboard, .append, error) { pboard.clearContents(); pboard.setString($0, forType: .string) }
    }

    @objc(copyAnswer:userData:error:)
    func copyAnswer(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        answer(pboard, .copy, error) { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            FloatingMessage.show("Copied \(text)")
        }
    }

    @objc(openInQuadra:userData:error:)
    func openInQuadra(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        Background.noteServiceRequest()
        switch QuickCalc.prepare(pboard.string(forType: .string) ?? "", options: Self.options) {
        case .failure(let f):
            fail(f.message, error)
        case .success(let expression):
            let model = AppModel.shared
            // An untouched tab (as on a fresh launch) is used rather than left empty beside the new one.
            if !(model.selected.text.isEmpty && model.selected.history.isEmpty) { model.newTab() }
            model.selected.setText(expression)
            if Background.active {
                Background.becomeForeground()
            } else {
                NSApp.activate(ignoringOtherApps: true)
                Background.showCalculator()
            }
        }
    }

    private func answer(_ pboard: NSPasteboard, _ action: QuickCalc.Action,
                        _ error: AutoreleasingUnsafeMutablePointer<NSString?>, deliver: (String) -> Void) {
        Background.noteServiceRequest()
        switch QuickCalc.output(for: pboard.string(forType: .string) ?? "", action: action, options: Self.options) {
        case .success(let text): deliver(text)
        case .failure(let f): fail(f.message, error)
        }
    }

    /// Reporting the error tells the other app the Service failed, so it keeps its selection.
    private func fail(_ message: String, _ error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        error.pointee = message as NSString
        FloatingMessage.show(message)
    }
}

/// Quadra running only to answer Services: no window, no Dock icon, never in front.
/// It quits by itself after a minute with nothing to do.
@MainActor
enum Background {
    private(set) static var active = false
    private static var launching = true
    private static var quitTask: Task<Void, Never>?
    private static var hider: NSObjectProtocol?
    private static var lastRequest = Date.distantPast

    /// A Service request that arrives while Quadra is still launching means it was launched for it.
    static func noteServiceRequest() {
        if launching { active = true }
        guard active else { return }
        lastRequest = Date()
        quitTask?.cancel()
        quitTask = Task {
            try? await Task.sleep(for: .seconds(60))
            if active, !Task.isCancelled { NSApp.terminate(nil) }
        }
    }

    /// Called at the end of launch. Returns whether Quadra should stay in the background.
    static func finishLaunching() -> Bool {
        launching = false
        guard active else { return false }
        // SwiftUI opens the calculator window after launch; keep it ordered out until asked for.
        hideWindows()
        hider = NotificationCenter.default.addObserver(forName: NSApplication.didUpdateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { hideWindows() }
        }
        return true
    }

    private static func hideWindows() {
        for w in NSApp.windows where w.isVisible && !(w is NSPanel) { w.orderOut(nil) }
        // Being launched for a Service can make Quadra the active app; hiding hands focus back to the
        // app the user was in. Only just after a request: later activation means the user opened Quadra.
        if NSApp.isActive, Date().timeIntervalSince(lastRequest) < 2 {
            NSApp.hide(nil)
            if FloatingMessage.isShowing { NSApp.unhideWithoutActivation() }   // hiding took the message too
        }
    }

    /// Brings the calculator window forward. After a Service launch SwiftUI may not have made it,
    /// so it's opened the way the Window menu does.
    static func showCalculator() {
        if let w = NSApp.windows.first(where: { $0.canBecomeMain && !$0.title.hasPrefix("Graph") }) {
            w.makeKeyAndOrderFront(nil)
            return
        }
        let items = NSApp.windowsMenu?.items ?? []
        if let item = items.first(where: { $0.title == "Calculator" }), let action = item.action {
            NSApp.sendAction(action, to: item.target, from: item)
        }
    }

    /// Become a normal app with a Dock icon and bring the window forward.
    static func becomeForeground() {
        active = false
        quitTask?.cancel()
        if let hider { NotificationCenter.default.removeObserver(hider) }
        hider = nil
        NSApp.setActivationPolicy(.regular)
        NSApp.unhide(nil)
        // The policy change takes a moment; activating in the same pass leaves the window behind.
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            showCalculator()
        }
    }
}
