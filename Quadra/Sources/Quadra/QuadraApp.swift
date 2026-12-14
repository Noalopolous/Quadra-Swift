import SwiftUI
import CalcEngine

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Tabs are drawn by the app; turn off AppKit's own window tabs.
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in _ = CurrencyRates.shared }   // starts loading exchange rates
        let stored = UserDefaults.standard.string(forKey: "appearance") ?? AppearancePreference.dark.rawValue
        (AppearancePreference(rawValue: stored) ?? .dark).apply()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct QuadraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @AppStorage("appearance") private var appearance: AppearancePreference = .dark

    var body: some Scene {
        Window("Calculator", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(idealWidth: 600, idealHeight: 720)
                .onAppear { appearance.apply() }
                .onChange(of: appearance) { _, new in new.apply() }
        }
        .defaultSize(width: 600, height: 720)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { CalculatorCommands(model: model) }

        Window("Graph", id: "graph") {
            GraphWindow()
                .environmentObject(model)
        }
        .defaultSize(width: 760, height: 760)
    }
}

struct CalculatorCommands: Commands {
    @ObservedObject var model: AppModel
    @AppStorage("exactAnswers") private var exact = false
    @AppStorage("keepOnTop") private var keepOnTop = false
    @AppStorage("compactMode") private var compact = false

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { model.newTab() }
                .keyboardShortcut("t")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Close Tab") {
                // In the graph window ⌘W closes that window, not a calculator tab.
                if let key = NSApp.keyWindow, key.identifier?.rawValue.hasPrefix("graph") == true || key.title == "Graph" {
                    key.performClose(nil)
                } else {
                    model.close()
                }
            }
                .keyboardShortcut("w")
        }
        CommandMenu("Tabs") {
            Button("Show Next Tab") { model.selectAdjacent(1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
            Button("Show Previous Tab") { model.selectAdjacent(-1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
            Divider()
            ForEach(1...9, id: \.self) { n in
                Button(n == 9 ? "Show Last Tab" : "Show Tab \(n)") { model.select(number: n) }
                    .keyboardShortcut(KeyEquivalent(Character("\(n)")), modifiers: .command)
            }
        }
        CommandMenu("Calculator") {
            ForEach(Array(CalcMode.allCases.enumerated()), id: \.element) { i, mode in
                Button(mode.title) { withAnimation(ModePicker.switchAnimation) { model.selected.showNotes = false; model.selected.mode = mode } }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.command, .option])
            }
            Button("Notes") { withAnimation(ModePicker.switchAnimation) { model.selected.showNotes = true } }
                .keyboardShortcut("4", modifiers: [.command, .option])
            Divider()
            Button("Toggle Degrees / Radians") { model.selected.toggleAngleMode() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Button("Graph") { model.openGraph() }
                .keyboardShortcut("g")
            Button("Show History") { model.selected.showHistory.toggle() }
                .keyboardShortcut("y")
            Button("Clear") { model.selected.clear() }
                .keyboardShortcut(.delete, modifiers: .command)
            Divider()
            Toggle("Exact Answers", isOn: $exact)
                .keyboardShortcut("e", modifiers: [.command, .option])
            Button(model.selected.approximateNext ? "Cancel Approximation" : "Approximate Next Answer") {
                ApproximateButton.toggle(model.selected, model)
            }
                .keyboardShortcut("a", modifiers: [.command, .option])
            Button("Copy Result") { model.copyResult(.plain) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Button("Copy as LaTeX") { model.copyResult(.latex) }
            Button("Copy Graph as Image") { model.copyGraphImage() }
        }
        CommandGroup(after: .windowArrangement) {
            Toggle("Keep on Top", isOn: $keepOnTop)
            Toggle("Compact Mode", isOn: $compact)
                .keyboardShortcut("m", modifiers: [.command, .option])
        }
    }
}
