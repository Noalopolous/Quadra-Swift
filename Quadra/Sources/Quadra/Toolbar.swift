import SwiftUI
import AppKit
import CalcEngine

// MARK: - Exchange rates

/// Daily reference rates from the European Central Bank (via frankfurter.dev), cached between launches.
@MainActor
final class CurrencyRates: ObservableObject {
    static let shared = CurrencyRates()
    @Published private(set) var rates: [String: Double] = [:]
    @Published private(set) var date: String?
    @Published private(set) var status: String?
    private var loading = false

    private struct Response: Codable { let base: String; let date: String; let rates: [String: Double] }

    private init() {
        if let data = UserDefaults.standard.data(forKey: "currencyRates"),
           let saved = try? JSONDecoder().decode(Response.self, from: data) { apply(saved) }
        refreshIfStale()
    }

    private func apply(_ r: Response) {
        var all = r.rates
        all[r.base] = 1
        rates = all
        date = r.date
    }

    func refreshIfStale() {
        let fetched = UserDefaults.standard.double(forKey: "currencyFetched")
        guard !loading, rates.isEmpty || Date().timeIntervalSince1970 - fetched > 12 * 3600 else { return }
        loading = true
        Task {
            defer { loading = false }
            do {
                let (data, _) = try await URLSession.shared.data(from: URL(string: "https://api.frankfurter.dev/v1/latest")!)
                apply(try JSONDecoder().decode(Response.self, from: data))
                UserDefaults.standard.set(data, forKey: "currencyRates")
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "currencyFetched")
                status = nil
            } catch {
                status = rates.isEmpty ? "Couldn't load exchange rates. Check your connection."
                                       : "Offline: using rates from \(date ?? "earlier")."
            }
        }
    }
}

// MARK: - Toolbar buttons

struct HistoryToolbarButton: View {
    @ObservedObject var tab: CalcTab

    var body: some View {
        Toggle(isOn: Binding(get: { tab.showHistory }, set: { v in withAnimation(.easeOut(duration: 0.15)) { tab.showHistory = v } })) {
            Label("History", systemImage: "clock.arrow.circlepath")
        }
        .toggleStyle(.button)
        .disabled(tab.showNotes)
        .help("History (⌘Y)")
    }
}

struct ExactToggle: View {
    @AppStorage("exactAnswers") private var exact = false

    var body: some View {
        Toggle(isOn: $exact) {
            Label("Exact answers", systemImage: "x.squareroot")
        }
        .toggleStyle(.button)
        .help(exact ? "Showing exact answers like π/3 and √2/2. Click for decimals (⌥⌘E)"
                    : "Showing decimals. Click for exact answers like π/3 and √2/2 (⌥⌘E)")
    }
}

struct ApproximateButton: View {
    @ObservedObject var tab: CalcTab
    @EnvironmentObject var model: AppModel
    @AppStorage("approxPlaces") private var places = 1
    static let choices = [-3, -2, -1, 0, 1, 2, 3, 4, 5, 6]

    var body: some View {
        Menu {
            Picker("Round to the nearest", selection: $places) {
                ForEach(Self.choices, id: \.self) { p in
                    Text("\(NumberFormatting.placeName(p).capitalizedFirst)   \(NumberFormatting.approximate(Complex(1234.56789), places: p))").tag(p)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label {
                Text("Approximate")
            } icon: {
                Image(systemName: tab.approximateNext ? "equal.circle.fill" : "equal.circle")
            }
        } primaryAction: {
            Self.toggle(tab, model)
        }
        .help(tab.approximateNext
              ? "Your next answer will be rounded to the nearest \(NumberFormatting.placeName(places)). Click to cancel (⌥⌘A)"
              : "Round your next answer to the nearest \(NumberFormatting.placeName(places)) (⌥⌘A). The arrow picks the precision.")
    }

    static func toggle(_ tab: CalcTab, _ model: AppModel) {
        tab.approximateNext.toggle()
        let places = UserDefaults.standard.object(forKey: "approxPlaces") as? Int ?? 1
        model.showToast(tab.approximateNext ? "≈ Next answer rounds to the nearest \(NumberFormatting.placeName(places))"
                                            : "Approximation off")
        tab.field?.focus()
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

struct LibraryButton: View {
    @ObservedObject var tab: CalcTab
    let palette: Palette
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: {
            Label("Variables & constants", systemImage: "books.vertical")
        }
        .help("Saved variables and a library of maths and science constants")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            LibraryView(tab: tab, palette: palette)
        }
    }
}

struct UnitsButton: View {
    @ObservedObject var tab: CalcTab
    let palette: Palette
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: {
            Label("Convert units", systemImage: "arrow.left.arrow.right")
        }
        .help("Unit and currency conversion. You can also type “5 km to mi” (⌥⌘U)")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            UnitConverterView(tab: tab, palette: palette)
        }
        .background(Button("") { shown.toggle() }.keyboardShortcut("u", modifiers: [.command, .option]).hidden())
    }
}

struct CopyMenu: View {
    @ObservedObject var tab: CalcTab
    @EnvironmentObject var model: AppModel

    var body: some View {
        Menu {
            if tab.showNotes {
                Button("Copy Notes with Answers") { model.copyNotes(tab) }
            } else {
                Button("Copy Result  ⇧⌘C") { model.copyResult(.plain) }.disabled(tab.result == nil)
                Button("Copy Expression and Result") { model.copyResult(.withExpression) }.disabled(tab.result == nil)
                Button("Copy as LaTeX") { model.copyResult(.latex) }.disabled(tab.result == nil)
            }
            Divider()
            Button("Copy Graph as Image") { model.copyGraphImage() }
        } label: {
            Label("Copy", systemImage: "doc.on.doc")
        }
        .help("Copy the answer as text or LaTeX, or the graph as an image")
    }
}

struct WindowMenu: View {
    @AppStorage("keepOnTop") private var keepOnTop = false
    @AppStorage("compactMode") private var compact = false

    var body: some View {
        Menu {
            Toggle("Keep on Top", isOn: $keepOnTop)
            Toggle("Compact Mode", isOn: $compact)
        } label: {
            Label("Window", systemImage: keepOnTop ? "pin.fill" : "pin")
        }
        .help("Keep the calculator above other windows, or shrink it to a compact keypad")
    }
}

// MARK: - Variables and constants

struct LibraryView: View {
    @ObservedObject var tab: CalcTab
    let palette: Palette
    @AppStorage("libraryPage") private var page = 0
    @State private var newName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $page) {
                Text("Variables").tag(0)
                Text("Constants").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if page == 0 { variables } else { constants }
        }
        .padding(14)
        .frame(width: 340)
    }

    private var variables: some View {
        VStack(alignment: .leading, spacing: 8) {
            let names = tab.session.variables.keys.sorted { a, b in a == "ans" ? true : b == "ans" ? false : a < b }
            if names.isEmpty {
                Text("No variables yet. Save an answer below, or type “a = 5”.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(names, id: \.self) { name in
                            LibraryRow(title: name, subtitle: name == "ans" ? "last answer" : nil,
                                       value: NumberFormatting.format(tab.session.variables[name]!), palette: palette,
                                       onInsert: { tab.insert(name) },
                                       onDelete: name == "ans" ? nil : { tab.session.variables.removeValue(forKey: name) })
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
            Divider()
            HStack {
                Text("Save answer as").font(.system(size: 12))
                TextField("a", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 44)
                    .onSubmit(save)
                Button("Save", action: save)
                    .disabled(!canSave)
                Spacer()
                if names.contains(where: { $0 != "ans" }) {
                    Button("Clear all") {
                        tab.session.variables = tab.session.variables.filter { $0.key == "ans" }
                    }
                    .buttonStyle(.plain).foregroundStyle(palette.accent).font(.system(size: 12))
                }
            }
            if tab.session.variables["ans"] == nil {
                Text("Calculate something first, then save it here.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    /// One letter (not e or i, which are constants), as the parser reads single letters as names.
    private var canSave: Bool {
        guard tab.session.variables["ans"] != nil, let stmt = try? Parser.parse(newName),
              case .expression(.variable(let v)) = stmt else { return false }
        return v == newName && v != "ans"
    }

    private func save() {
        guard canSave, let v = tab.session.variables["ans"] else { return }
        tab.session.variables[newName] = v
        newName = ""
    }

    private var constants: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(ConstantsLibrary.groups, id: \.title) { group in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.title.uppercased())
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                            .padding(.leading, 8)
                        ForEach(group.items) { c in
                            LibraryRow(title: c.symbol, subtitle: c.name,
                                       value: c.unit.isEmpty ? Self.preview(c.insert) : "\(Self.preview(c.insert)) \(c.unit)",
                                       palette: palette, onInsert: { tab.insert(c.insert) }, onDelete: nil)
                        }
                    }
                }
            }
        }
        .frame(height: 320)
    }

    private static func preview(_ insert: String) -> String {
        guard let v = try? Evaluator.evaluate(Parser.parseExpression(insert), EvalContext()) else { return insert }
        return NumberFormatting.format(v)
    }
}

private struct LibraryRow: View {
    let title: String
    let subtitle: String?
    let value: String
    let palette: Palette
    let onInsert: () -> Void
    let onDelete: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onInsert) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.system(size: 14, weight: .semibold)).frame(minWidth: 28, alignment: .leading)
                    if let subtitle { Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 6)
                    Text(value).font(.system(size: 12, design: .monospaced)).foregroundStyle(palette.accent).lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Insert \(title)")
            if let onDelete {
                Button(action: onDelete) { Image(systemName: "trash").font(.system(size: 11)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Delete \(title)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? palette.keyHover : .clear))
        .onHover { hovering = $0 }
    }
}

// MARK: - Unit converter

struct UnitConverterView: View {
    @ObservedObject var tab: CalcTab
    let palette: Palette
    @ObservedObject private var currency = CurrencyRates.shared
    @AppStorage("unitCategory") private var category = "Length"
    @AppStorage("unitFrom") private var fromID = "Length:km"
    @AppStorage("unitTo") private var toID = "Length:mi"
    @State private var amount = "1"

    private var units: [UnitDef] { Units.units(in: category, rates: currency.rates) }
    private var from: UnitDef? { units.first { $0.id == fromID } }
    private var to: UnitDef? { units.first { $0.id == toID } }

    private var output: Double? {
        guard let from, let to else { return nil }
        var session = tab.session
        let r = Calculator.evaluate(amount.isEmpty ? "0" : amount, session: &session)
        guard r.kind == .value, let v = r.value?.realValue else { return nil }
        return Units.convert(v, from: from, to: to)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Convert", selection: $category) {
                ForEach(Units.categories, id: \.self) { Text($0).tag($0) }
            }
            .onChange(of: category) { resetUnits() }

            HStack(spacing: 8) {
                TextField("Amount", text: $amount)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 15))
                    .frame(width: 110)
                unitPicker($fromID)
            }
            HStack(spacing: 8) {
                Button { swap(&fromID, &toID) } label: { Image(systemName: "arrow.up.arrow.down") }
                    .help("Swap units")
                Spacer()
            }
            HStack(spacing: 8) {
                Text(output.map(NumberFormatting.format) ?? "—")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.accent)
                    .textSelection(.enabled)
                    .frame(width: 110, alignment: .leading)
                    .lineLimit(1).minimumScaleFactor(0.5)
                unitPicker($toID)
            }

            if category == Units.currencyCategory {
                Text(currency.status ?? "European Central Bank rates\(currency.date.map { " from \($0)" } ?? "")")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }

            HStack {
                Button("Insert") {
                    if let output { tab.insert(NumberFormatting.format(output)) }
                }
                .disabled(output == nil)
                Button("Copy") {
                    guard let output, let to else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("\(NumberFormatting.format(output)) \(to.symbol)", forType: .string)
                }
                .disabled(output == nil)
                Spacer()
            }
            Text("Tip: type “5 km to mi” or “20 USD in EUR” straight into the calculator.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 330)
        .onAppear {
            currency.refreshIfStale()
            if from == nil || to == nil { resetUnits() }
        }
        // Rates arrive after the popover may already be open.
        .onChange(of: currency.rates.count) { if from == nil || to == nil { resetUnits() } }
    }

    private func unitPicker(_ selection: Binding<String>) -> some View {
        Picker("", selection: selection) {
            ForEach(units) { u in Text("\(u.name.capitalizedFirst) (\(u.symbol))").tag(u.id) }
        }
        .labelsHidden()
    }

    private func resetUnits() {
        let list = units
        let defaults = [Units.currencyCategory: ("USD", "EUR")][category]
        fromID = list.first { $0.symbol == defaults?.0 }?.id ?? list.first?.id ?? ""
        toID = list.first { $0.symbol == defaults?.1 }?.id ?? (list.count > 1 ? list[1].id : fromID)
    }
}

/// Light/dark switch: a track with a sun and a moon, and a knob that slides over the active one.
/// A tap starts the knob sliding and the theme crossfading together. The fade covers only the
/// window content, not the toolbar, so the knob stays visible as it moves.
struct AppearanceSwitch: View {
    @Binding var appearance: AppearancePreference
    let palette: Palette
    /// Where the knob is drawn while it slides ahead of the theme; nil follows the theme.
    @State private var knobDark: Bool?
    private static let width: CGFloat = 50, height: CGFloat = 26, knob: CGFloat = 20
    private static let slide = Animation.spring(duration: 0.28, bounce: 0.18)

    var body: some View {
        let dark = knobDark ?? (appearance == .dark)
        ZStack {
            Capsule().fill(palette.functionKey)
                .overlay(Capsule().strokeBorder(palette.border))
            HStack {
                Image(systemName: "sun.max.fill")
                Spacer()
                Image(systemName: "moon.fill")
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(palette.secondaryText.opacity(0.7))
            .padding(.horizontal, 7)
            Circle().fill(palette.accent)
                .frame(width: Self.knob, height: Self.knob)
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                .overlay(
                    Image(systemName: dark ? "moon.fill" : "sun.max.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.onAccent)
                        .contentTransition(.symbolEffect(.replace))
                        .rotationEffect(.degrees(dark ? 0 : -180))
                )
                .offset(x: (dark ? 1 : -1) * (Self.width - Self.knob - 6) / 2)
        }
        .frame(width: Self.width, height: Self.height)
        .contentShape(Capsule())
        .onTapGesture {
            guard knobDark == nil else { return }   // ignore taps mid-switch
            let target = !dark
            withAnimation(Self.slide) { knobDark = target }
            DispatchQueue.main.async {   // let the slide start before the snapshot is taken
                AppearanceFade.run {
                    appearance = target ? .dark : .light
                    appearance.apply()
                }
                knobDark = nil
            }
        }
        .accessibilityAddTraits(.isButton)
        .help(dark ? "Switch to Light Mode" : "Switch to Dark Mode")
        .accessibilityLabel("Dark Mode")
        .accessibilityValue(dark ? "On" : "Off")
    }
}

/// Crossfades every open window from its current look to whatever `change` produces:
/// each window is covered by a snapshot of itself, the change is applied underneath,
/// and the snapshot fades out. Colours read from the colour scheme can't animate on their own.
@MainActor
enum AppearanceFade {
    static func run(duration: TimeInterval = 0.16, _ change: () -> Void) {
        var covers: [NSView] = []
        for window in NSApp.windows where window.isVisible {
            // Only the content is snapshotted: the toolbar's glass can't be captured this way, so the
            // cover sits just above the content and below the title bar, which updates on its own.
            guard let content = window.contentView, let frame = content.superview,
                  let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { continue }
            content.cacheDisplay(in: content.bounds, to: rep)
            let image = NSImage(size: content.bounds.size)
            image.addRepresentation(rep)
            let cover = NSImageView(frame: content.frame)
            cover.image = image
            cover.imageScaling = .scaleAxesIndependently
            cover.autoresizingMask = [.width, .height]
            cover.wantsLayer = true
            frame.addSubview(cover, positioned: .above, relativeTo: content)
            covers.append(cover)
        }
        change()
        // One runloop turn lets SwiftUI draw the new theme under the covers before they fade.
        DispatchQueue.main.async {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = duration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                covers.forEach { $0.animator().alphaValue = 0 }
            } completionHandler: {
                covers.forEach { $0.removeFromSuperview() }
            }
        }
    }
}
