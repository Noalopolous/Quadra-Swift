import SwiftUI
import AppKit

/// Quadra › Settings (⌘,): options for the "Quadra: …" Services in other apps.
struct SettingsView: View {
    @AppStorage("servicesExact") private var exact = false

    var body: some View {
        Form {
            Section("Calculate in any app") {
                Toggle("Use exact answers in Services", isOn: $exact)
                    .accessibilityLabel("Use exact answers in Services")
                Text("Select a calculation in any app, then choose Services › Quadra: Replace with Answer, Append Answer, Copy Answer or Open in Quadra. With exact answers on, 1/3 stays 1/3 instead of 0.333333333333.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Keyboard shortcuts") {
                Text("Give these commands keyboard shortcuts in System Settings › Keyboard › Keyboard Shortcuts › Services › Text.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Keyboard Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .accessibilityHint("Opens System Settings, where you can assign shortcuts to Quadra's Services")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }
}
