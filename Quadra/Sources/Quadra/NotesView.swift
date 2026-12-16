import SwiftUI
import CalcEngine

/// Notes mode: a notebook where every line is worked out as you type, with its answer beside it.
/// Lines see the variables above them; "total" adds up the numbers since the last blank line.
struct NotesView: View {
    @ObservedObject var tab: CalcTab
    @ObservedObject private var currency = CurrencyRates.shared
    let palette: Palette
    @FocusState private var focus: Int?
    @AppStorage("exactAnswers") private var exact = false

    var body: some View {
        let results = Notes.evaluate(tab.notes, session: tab.session, rates: currency.rates)
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(tab.notes.indices, id: \.self) { i in
                            row(i, results[i]).id(i)
                        }
                    }
                    .padding(.vertical, 8)
                }
                .onChange(of: focus) { _, f in
                    tab.focusedNote = f
                    if let f { withAnimation(Motion.move) { proxy.scrollTo(f) } }
                }
            }
            Divider().overlay(palette.border)
            HStack {
                Text("“Rent: 1200” labels a line · “total” sums the lines above · “5 km to mi” converts · // comments")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Button("Clear") { tab.notes = [""]; focus = 0 }
                    .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(palette.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onAppear { focus = min(tab.focusedNote ?? tab.notes.count - 1, tab.notes.count - 1) }
    }

    private func row(_ i: Int, _ result: CalcResult?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            TextField(i == 0 && tab.notes.count == 1 ? "Type a calculation, e.g. Coffee: 4.50 × 5" : "",
                      text: Binding(get: { tab.notes.indices.contains(i) ? tab.notes[i] : "" },
                                    set: { if tab.notes.indices.contains(i) { tab.notes[i] = $0 } }))
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .foregroundStyle(isComment(i) ? palette.secondaryText : palette.text)
                .focused($focus, equals: i)
                .onSubmit {
                    tab.notes.insert("", at: i + 1)
                    focus = i + 1
                }
                .onKeyPress(.upArrow) { move(i, -1) }
                .onKeyPress(.downArrow) { move(i, 1) }
                .onKeyPress(.delete) {
                    // Backspace on an empty line removes it, like a text editor joining lines.
                    guard tab.notes[i].isEmpty, tab.notes.count > 1 else { return .ignored }
                    tab.notes.remove(at: i)
                    focus = max(0, i - 1)
                    return .handled
                }
            if let result {
                Text(answer(result))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)
                    .textSelection(.enabled)
                    .help("Click to select, ⌘C to copy")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .background(focus == i ? palette.keyHover : .clear)
    }

    private func answer(_ r: CalcResult) -> String {
        switch r.kind {
        case .assignment: return r.value.map(NumberFormatting.format) ?? r.text
        case .value: return (exact ? r.exactText : nil) ?? r.text
        default: return r.text
        }
    }

    private func isComment(_ i: Int) -> Bool {
        let t = tab.notes[i].trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("//") || t.hasPrefix("#")
    }

    private func move(_ i: Int, _ d: Int) -> KeyPress.Result {
        let j = i + d
        guard tab.notes.indices.contains(j) else { return .ignored }
        focus = j
        return .handled
    }
}
