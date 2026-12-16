import SwiftUI
import CalcEngine

struct HistoryEntry: Identifiable, Equatable {
    let id = UUID()
    let input: String
    let result: CalcResult
    let mode: CalcMode
}

/// One browser-style tab: its own input, history, mode, angle unit and variables.
@MainActor
final class CalcTab: ObservableObject, Identifiable {
    let id = UUID()
    @Published var text = ""
    @Published var history: [HistoryEntry] = []
    @Published var session = CalcSession()
    @Published var result: CalcResult?
    @Published var errorCount = 0   // bumped when Return gives an error; drives the nudge
    @Published var answerCount = 0  // bumped when Return gives an answer; drives the border pulse
    @Published var resultInput: String?
    @Published var showHistory = false
    /// Round the next answer (to the places chosen in the ≈ menu), then switch back off.
    @Published var approximateNext = false
    /// Notes mode: a notebook of lines, each with its answer, instead of the keypad.
    @Published var showNotes = false
    @Published var notes: [String] = [""]
    @Published var focusedNote: Int?

    /// The text field controller, set while this tab's field is on screen.
    weak var field: ExpressionFieldController?
    private var recallIndex: Int?

    var mode: CalcMode {
        get { session.mode }
        set { session.mode = newValue; field?.focus() }
    }

    var title: String {
        guard let last = history.first?.input else { return "New Tab" }
        return last.count > 18 ? String(last.prefix(17)) + "…" : last
    }

    /// The expression that Graph acts on: what's typed, else the last submitted one.
    var currentExpression: String? {
        let typed = text.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty { return typed }
        return history.first?.input
    }

    func setText(_ s: String) {
        text = s
        field?.setText(s)
    }

    func submit() {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        var r = Units.evaluate(input, session: &session, rates: CurrencyRates.shared.rates)
            ?? Calculator.evaluate(input, session: &session)
        if approximateNext && r.kind == .value {
            r = r.approximated(places: UserDefaults.standard.object(forKey: "approxPlaces") as? Int ?? 1)
            approximateNext = false
        }
        result = r
        resultInput = input
        history.insert(HistoryEntry(input: input, result: r, mode: mode), at: 0)
        if history.count > 200 { history.removeLast() }
        recallIndex = nil
        // Keep the input on errors so it can be fixed; clear it on success.
        if r.isError { errorCount += 1 } else { answerCount += 1 }
        if !r.isError { setText("") }
        field?.focus()
    }

    func clear() {
        setText("")
        result = nil
        resultInput = nil
        recallIndex = nil
        field?.focus()
    }

    /// Whether a leading binary operator should continue from the previous answer.
    var continuesFromAnswer: Bool {
        text.isEmpty && result?.kind == .value && session.variables["ans"] != nil
    }

    /// Puts text where the user is typing: the caret in the field, or the end of the current note.
    /// A number glued to a previous number would merge with it ("2" then "299792458"), so add ×.
    func insert(_ s: String) {
        if showNotes {
            let i = min(focusedNote ?? notes.count - 1, notes.count - 1)
            let needsTimes = ExpressionFieldController.endsOperand(notes[i]) && !s.hasPrefix(")")
            notes[i] += (needsTimes ? "×" : "") + s
            return
        }
        guard let field else { text += s; return }
        let before = field.textBeforeCaret
        let needsTimes = ExpressionFieldController.endsOperand(before) && s.first.map { $0.isNumber || $0 == "(" } == true
        field.insert((needsTimes ? "×" : "") + s)
    }

    /// What's on screen as the answer, honouring the Exact setting.
    func displayText(_ r: CalcResult) -> String {
        (UserDefaults.standard.bool(forKey: "exactAnswers") ? r.exactText : nil) ?? r.text
    }

    func toggleAngleMode() {
        session.angleMode = session.angleMode == .degrees ? .radians : .degrees
        UserDefaults.standard.set(session.angleMode.rawValue, forKey: "angleMode")
        field?.focus()
    }

    func recallHistory(older: Bool) {
        guard !history.isEmpty else { return }
        var idx = recallIndex ?? -1
        idx += older ? 1 : -1
        if idx < 0 {
            recallIndex = nil
            setText("")
            return
        }
        idx = min(idx, history.count - 1)
        recallIndex = idx
        setText(history[idx].input)
    }

    func use(_ entry: HistoryEntry) {
        setText(entry.input)
        showHistory = false
        field?.focus()
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var tabs: [CalcTab]
    @Published var selectedID: UUID
    @Published var toast: String?
    /// Bumped to ask the main window to open (or bring forward) the live graph window.
    @Published var graphOpenCount = 0
    /// The graph shown beside the calculator instead of in its own window.
    @Published var showDockedGraph = false

    private var toastTask: Task<Void, Never>?

    /// The one model, also reached by Services (Open in Quadra).
    static let shared = AppModel()

    private init() {
        let first = CalcTab()
        // The angle unit last chosen, remembered between launches (Services use it too).
        if let saved = UserDefaults.standard.string(forKey: "angleMode"), let mode = AngleMode(rawValue: saved) {
            first.session.angleMode = mode
        }
        tabs = [first]
        selectedID = first.id
    }

    var selected: CalcTab {
        tabs.first { $0.id == selectedID } ?? tabs[0]
    }

    func newTab() {
        let tab = CalcTab()
        // New tabs start in the same mode as the current one, like a browser keeps context.
        tab.session.mode = selected.mode
        tab.session.angleMode = selected.session.angleMode
        if let idx = tabs.firstIndex(where: { $0.id == selectedID }) {
            tabs.insert(tab, at: idx + 1)
        } else {
            tabs.append(tab)
        }
        selectedID = tab.id
    }

    func close(_ id: UUID? = nil) {
        let target = id ?? selectedID
        guard let idx = tabs.firstIndex(where: { $0.id == target }) else { return }
        if tabs.count == 1 {
            // Closing the last tab leaves a fresh one rather than an empty window.
            let fresh = CalcTab()
            tabs = [fresh]
            selectedID = fresh.id
            return
        }
        tabs.remove(at: idx)
        if target == selectedID {
            selectedID = tabs[min(idx, tabs.count - 1)].id
        }
    }

    /// Cmd+1…8 pick that tab; Cmd+9 is always the last tab, as in browsers.
    func select(number: Int) {
        guard !tabs.isEmpty else { return }
        let idx = number == 9 ? tabs.count - 1 : number - 1
        guard tabs.indices.contains(idx) else { return }
        selectedID = tabs[idx].id
    }

    func selectAdjacent(_ offset: Int) {
        guard let idx = tabs.firstIndex(where: { $0.id == selectedID }) else { return }
        let next = (idx + offset + tabs.count) % tabs.count
        selectedID = tabs[next].id
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(Motion.move) { toast = message }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.exit) { self?.toast = nil }
        }
    }

    func openGraph() {
        let tab = selected
        guard tab.mode != .algebra else {
            showToast("Graphing lives in Trigonometry and Calculus modes")
            return
        }
        if UserDefaults.standard.object(forKey: "graphPopOut") as? Bool ?? true {
            graphOpenCount += 1
        } else {
            // Next run-loop turn: the clicked graph key finishes its release first, so the dock
            // animation moves it with every other key instead of in its own transaction.
            DispatchQueue.main.async { self.showDockedGraph.toggle() }
        }
    }

    /// The graph on screen (docked or in its window), for Copy Graph as Image.
    weak var graphView: NSView?

    enum CopyStyle { case plain, withExpression, latex }

    func copyResult(_ style: CopyStyle) {
        let tab = selected
        guard let r = tab.result, let input = tab.resultInput, !r.isError else {
            showToast("Nothing to copy yet")
            return
        }
        let answer = tab.displayText(r)
        let eq = r.isApproximation ? "≈" : "="
        let text: String
        switch style {
        case .plain: text = answer
        case .withExpression: text = r.kind == .value ? "\(input) \(eq) \(answer)" : "\(input): \(answer)"
        case .latex:
            let lhs = Latex.format(input) ?? input
            let number = r.unit.map { answer.replacingOccurrences(of: " " + $0, with: "") } ?? answer
            let rhs = (Latex.format(number) ?? number) + (r.unit.map { "\\,\\text{\($0)}" } ?? "")
            text = r.kind == .value ? "\(lhs) \(r.isApproximation ? "\\approx" : "=") \(rhs)" : lhs
        }
        copy(text)
        showToast(style == .latex ? "Copied LaTeX" : "Copied \(text.count > 28 ? String(text.prefix(27)) + "…" : text)")
    }

    func copyNotes(_ tab: CalcTab) {
        let results = Notes.evaluate(tab.notes, session: tab.session, rates: CurrencyRates.shared.rates)
        let lines = zip(tab.notes, results).map { line, r in r.map { "\(line) = \(tab.displayText($0))" } ?? line }
        copy(lines.joined(separator: "\n"))
        showToast("Copied notes")
    }

    func copyGraphImage() {
        guard let view = graphView, let content = view.window?.contentView else {
            showToast("Open a graph first (⌘G)")
            return
        }
        let rect = view.convert(view.bounds, to: content)
        guard let rep = content.bitmapImageRepForCachingDisplay(in: rect) else { return }
        content.cacheDisplay(in: rect, to: rep)
        let image = NSImage(size: rect.size)
        image.addRepresentation(rep)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        showToast("Copied graph image")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

struct GraphRequest: Identifiable {
    var id: String { "\(mode)|\(angleMode)|\(input)|" + overlays.map(\.label).joined(separator: "|") }
    let input: String
    let plan: Calculator.GraphPlan
    let mode: CalcMode
    let angleMode: AngleMode
    var overlays: [OverlayCurve] = []
}

/// Another tab's graph drawn on top of this one.
struct OverlayCurve {
    let label: String
    let function: (Double) -> Double
}
