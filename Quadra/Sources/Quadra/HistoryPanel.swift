import SwiftUI

/// The history dropdown under the input card. It grows with its entries, up to the room left
/// below the card (`maxHeight`), so a long history gets most of the window instead of a small box.
struct HistoryPanel: View {
    @ObservedObject var tab: CalcTab
    let palette: Palette
    var maxHeight: CGFloat = 420
    private static let rowHeight: CGFloat = 44, headerHeight: CGFloat = 42

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("History").font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.secondaryText)
                if !tab.history.isEmpty {
                    Text("\(tab.history.count)")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(palette.secondaryText.opacity(0.8))
                }
                Spacer()
                if !tab.history.isEmpty {
                    Button("Clear") { tab.history.removeAll() }
                        .buttonStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.accent)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: Self.headerHeight)
            if tab.history.isEmpty {
                Text("Nothing yet. Results you calculate in this tab show up here.")
                    .font(.system(size: 14))
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(tab.history) { entry in
                            HistoryRow(entry: entry, palette: palette) { tab.use(entry) }
                                .frame(height: Self.rowHeight)
                        }
                    }
                    .padding(.bottom, 6)
                }
                // Hug the rows until they fill the room, then scroll.
                .frame(height: min(CGFloat(tab.history.count) * Self.rowHeight + 6,
                                   max(Self.rowHeight * 3, maxHeight - Self.headerHeight)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
    }
}

struct HistoryRow: View {
    let entry: HistoryEntry
    let palette: Palette
    let action: () -> Void
    @AppStorage("exactAnswers") private var exact = false
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(entry.input)
                    .font(.system(size: 15))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 12)
                Text(entry.result.isError ? "error" : (entry.result.isApproximation ? "≈ " : "") + (exact ? entry.result.exactText ?? entry.result.text : entry.result.text))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(entry.result.isError ? palette.error : palette.accent)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hovering ? palette.keyHover : .clear)
                .padding(.horizontal, 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Use this expression")
    }
}
