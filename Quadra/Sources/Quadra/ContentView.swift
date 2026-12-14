import SwiftUI
import CalcEngine

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("appearance") private var appearance: AppearancePreference = .dark
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openWindow) private var openWindow
    @State private var window: NSWindow?
    @AppStorage("keepOnTop") private var keepOnTop = false
    @AppStorage("compactMode") private var compact = false
    @State private var normalFrame: NSRect?            // window frame to restore when leaving compact mode
    private static let calcMinWidth: CGFloat = 540
    // Docking: the calculator column keeps a fixed width while the window grows or shrinks
    // around it, so the keypad never re-lays out mid-animation.
    @State private var calcWidth: CGFloat = 600       // measured while undocked
    @State private var pinnedWidth: CGFloat?          // held from docking until the window has shrunk back
    @State private var dockedMinimum = false          // raise the window minimum only once it's wide
    @State private var stageWidth: CGFloat?           // content held at the end width while the window animates
    private static let dockAnimation = Animation.easeInOut(duration: 0.35)
    private static let graphWidth: CGFloat = 760

    private static let minGraphWidth: CGFloat = 600   // GraphView's own minimum width; any less and the row overflows

    /// Calculator width while docked: its current width. On a narrow screen the graph gets less room
    /// rather than the keypad squeezing mid-animation; only a screen too small for both narrows it.
    private var dockWidth: CGFloat {
        let screen = window?.screen?.visibleFrame.width ?? .infinity
        return max(540, min(calcWidth, screen - 1 - Self.minGraphWidth))
    }

    var body: some View {
        let p = Palette.current(scheme)
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if !compact { TabBar(palette: p) }
                CalculatorPane(tab: model.selected, palette: p, compact: compact)
                    .id(model.selectedID)   // each tab gets its own text field
            }
            .frame(width: model.showDockedGraph ? (pinnedWidth ?? dockWidth) : pinnedWidth)
            .frame(minWidth: compact ? 360 : Self.calcMinWidth)
            // Sized first, so a pinned calculator keeps its width. Without this the HStack split the
            // window evenly between it and the graph, centring the wider keypad in a narrower slot.
            .layoutPriority(1)
            .background(GeometryReader { g in
                Color.clear.onChange(of: g.size.width, initial: true) { _, w in
                    if !model.showDockedGraph && pinnedWidth == nil { calcWidth = w }
                }
            })
            if model.showDockedGraph {
                Divider()
                // The GeometryReader takes exactly the space left over and never reports the graph's
                // own (wider) ideal size back to the HStack, which otherwise overflowed and re-centred
                // the row, pushing the calculator off the left edge.
                GeometryReader { g in
                    GraphWindow(docked: true)
                        .frame(width: g.size.width, height: g.size.height, alignment: .leading)
                }
                .clipped()
                .transition(.opacity)
            }
        }
        // While the window resizes, lay the content out once at its end width and let the window
        // reveal or cover it, so nothing re-lays out (or gets re-centred) frame by frame.
        .frame(width: stageWidth, alignment: .leading)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipped()
        .frame(minWidth: dockedMinimum ? (pinnedWidth ?? 540) + 1 + Self.minGraphWidth : (compact ? 360 : Self.calcMinWidth))
        .animation(Self.dockAnimation, value: model.showDockedGraph)
        .background(p.background)
        .frame(minHeight: compact ? 430 : 640)
        .background(WindowReader { window = $0; $0.level = keepOnTop ? .floating : .normal })
        .onChange(of: keepOnTop) { _, on in window?.level = on ? .floating : .normal }
        .onChange(of: compact) { _, on in setCompact(on) }
        .onChange(of: model.showDockedGraph) { _, docked in
            // Widen the window to make room for the docked graph, and give the room back when it goes,
            // on the same curve as the SwiftUI side so the two move as one.
            let width = pinnedWidth ?? dockWidth
            if docked { pinnedWidth = width } else { dockedMinimum = false }
            guard let window else { return }
            var frame = window.frame
            frame.size.width = docked ? max(frame.width, width + 1 + Self.graphWidth) : width
            if let visible = window.screen?.visibleFrame {
                // Never ask for more than the screen: AppKit would clamp it and the window would jump.
                frame.size.width = min(frame.width, visible.width)
                if frame.maxX > visible.maxX { frame.origin.x = max(visible.minX, visible.maxX - frame.width) }
            }
            stageWidth = max(frame.width, window.frame.width)
            WindowResizer.animate(window, to: frame, duration: 0.35) {
                guard model.showDockedGraph == docked else { return }   // toggled again mid-animation
                stageWidth = nil
                if docked { dockedMinimum = true } else { pinnedWidth = nil }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(message: toast, palette: p)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .toolbar {
            if #available(macOS 26, *) {
                ToolbarItem(placement: .navigation) { logo(p) }.sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .navigation) { logo(p) }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                HistoryToolbarButton(tab: model.selected)
                ExactToggle()
                ApproximateButton(tab: model.selected)
                LibraryButton(tab: model.selected, palette: p)
                UnitsButton(tab: model.selected, palette: p)
                CopyMenu(tab: model.selected)
                WindowMenu()
            }
            if #available(macOS 26, *) {
                ToolbarItem(placement: .primaryAction) { AppearanceSwitch(appearance: $appearance, palette: p) }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .primaryAction) { AppearanceSwitch(appearance: $appearance, palette: p) }
            }
        }
        .toolbarBackground(p.tabBar, for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .onChange(of: model.graphOpenCount) {
            let calculator = window
            openWindow(id: "graph")
            // Hand focus back so typing keeps going into the calculator while the graph follows along.
            DispatchQueue.main.async {
                calculator?.makeKeyAndOrderFront(nil)
                model.selected.field?.focus()
            }
        }
        .tint(p.accent)
    }

    /// Compact mode hides the tabs and mode picker and shrinks the window to a small keypad,
    /// keeping its top-left corner where it is. Leaving it puts the old frame back.
    /// The Quadra mark at the start of the toolbar, in the text colour so it suits either theme.
    @ViewBuilder private func logo(_ p: Palette) -> some View {
        if let image = NSImage(named: "Logo") {
            Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                .frame(height: 15)
                .foregroundStyle(p.text)
                .padding(.horizontal, 4)
                .help("Quadra")
                .accessibilityLabel("Quadra")
        }
    }

    private func setCompact(_ on: Bool) {
        guard let window else { return }
        if on && model.showDockedGraph {
            // Close the docked graph first; its own window animation would fight this one.
            model.showDockedGraph = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { setCompact(true) }
            return
        }
        var target: NSRect
        if on {
            normalFrame = window.frame
            target = window.frame
            target.size = NSSize(width: 420, height: 520)
            target.origin.y = window.frame.maxY - target.height
        } else {
            target = normalFrame ?? NSRect(x: window.frame.minX, y: window.frame.maxY - 720, width: 600, height: 720)
        }
        WindowResizer.animate(window, to: target, duration: 0.3) {}
    }
}

// MARK: - Tabs

struct TabBar: View {
    @EnvironmentObject var model: AppModel
    let palette: Palette

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(model.tabs.enumerated()), id: \.element.id) { index, tab in
                        TabItem(tab: tab, index: index, palette: palette)
                    }
                }
                .padding(.horizontal, 8)
            }
            Button { model.newTab() } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.secondaryText)
            .help("New Tab (⌘T)")
            .padding(.trailing, 8)
        }
        .frame(height: 38)
        .background(palette.tabBar)
    }
}

struct TabItem: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var tab: CalcTab
    let index: Int
    let palette: Palette
    @State private var hovering = false

    var body: some View {
        let selected = model.selectedID == tab.id
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(selected ? palette.accent : palette.secondaryText)
            Text(tab.title)
                .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? palette.text : palette.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Button { model.close(tab.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(hovering ? palette.keyHover : .clear))
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.secondaryText)
            .opacity(selected || hovering ? 1 : 0)
            .help("Close Tab (⌘W)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minWidth: 110, idealWidth: 160, maxWidth: 180, minHeight: 32, maxHeight: 32)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8)
                .fill(selected ? palette.selectedTab : (hovering ? palette.keyHover : .clear))
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(selected ? palette.accent : .clear)
                .frame(height: 2)
                .padding(.horizontal, 8)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.selectedID = tab.id }
        .onHover { hovering = $0 }
        .help(index < 9 ? "\(tab.title) (⌘\(index + 1))" : tab.title)
        .padding(.top, 6)
    }

    private var icon: String {
        if tab.showNotes { return "note.text" }
        switch tab.mode {
        case .algebra: return "x.squareroot"
        case .trigonometry: return "angle"
        case .calculus: return "function"
        }
    }
}

// MARK: - Calculator

struct CalculatorPane: View {
    @ObservedObject var tab: CalcTab
    let palette: Palette
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 10 : 14) {
            if tab.showNotes {
                NotesView(tab: tab, palette: palette)
                    .transition(.opacity)
            } else {
                InputCard(tab: tab, palette: palette)
                    .zIndex(2)
                ResultView(tab: tab, palette: palette, compact: compact)
            }
            if !compact { ModePicker(tab: tab, palette: palette) }
            if !tab.showNotes {
                KeypadView(tab: tab, palette: palette)
            }
        }
        .padding(compact ? 12 : 16)
    }
}

struct InputCard: View {
    @ObservedObject var tab: CalcTab
    let palette: Palette

    var body: some View {
        HStack(spacing: 8) {
            ExpressionField(tab: tab, textColor: palette.text, placeholderColor: palette.secondaryText.opacity(0.7))
                .frame(height: 34)
            Button {
                withAnimation(.easeOut(duration: 0.15)) { tab.showHistory.toggle() }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .rotationEffect(.degrees(tab.showHistory ? 180 : 0))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(tab.showHistory ? palette.accent.opacity(0.18) : .clear))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(tab.showHistory ? palette.accent : palette.secondaryText)
            .help("History (⌘Y)")
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
        .overlay(alignment: .topLeading) {
            if tab.showHistory {
                HistoryPanel(tab: tab, palette: palette)
                    .offset(y: 58)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

struct HistoryPanel: View {
    @ObservedObject var tab: CalcTab
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("History").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.secondaryText)
                Spacer()
                if !tab.history.isEmpty {
                    Button("Clear") { tab.history.removeAll() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            if tab.history.isEmpty {
                Text("Nothing yet. Results you calculate in this tab show up here.")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(tab.history) { entry in
                            HistoryRow(entry: entry, palette: palette) { tab.use(entry) }
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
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
                    .font(.system(size: 14))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(entry.result.isError ? "error" : (entry.result.isApproximation ? "≈ " : "") + (exact ? entry.result.exactText ?? entry.result.text : entry.result.text))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(entry.result.isError ? palette.error : palette.accent)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(hovering ? palette.keyHover : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Use this expression")
    }
}

struct ResultView: View {
    @ObservedObject var tab: CalcTab
    let palette: Palette
    var compact = false
    @AppStorage("exactAnswers") private var exact = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if let input = tab.resultInput, let result = tab.result {
                Text(input)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
                resultLine(result)
                // In exact mode the decimal moves to the second line; otherwise it's the fraction, if any.
                if let detail = exact && result.exactText != nil ? "≈ " + result.text : result.detail {
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, minHeight: compact ? 56 : 76, alignment: .bottomTrailing)
        .overlay(alignment: .topLeading) {
            if tab.approximateNext {
                Label("Next answer ≈ nearest \(NumberFormatting.placeName(UserDefaults.standard.object(forKey: "approxPlaces") as? Int ?? 1))",
                      systemImage: "equal.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(palette.accent.opacity(0.14)))
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder private func resultLine(_ result: CalcResult) -> some View {
        switch result.kind {
        case .error:
            Text(result.text)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(palette.error)
                .multilineTextAlignment(.trailing)
                .lineLimit(3)
        case .value:
            Text((result.isApproximation ? "≈ " : "= ") + ((exact ? result.exactText : nil) ?? result.text))
                .font(.system(size: compact ? 28 : 34, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
        default:
            Text(result.text)
                .font(.system(size: result.text.count > 30 ? 20 : 28, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.text)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct ModePicker: View {
    @ObservedObject var tab: CalcTab
    let palette: Palette
    @Namespace private var ns
    /// One curve for the mode pill and the keypad so they move together.
    static let switchAnimation = Animation.easeInOut(duration: 0.25)

    var body: some View {
        HStack(spacing: 4) {
            ForEach(CalcMode.allCases.map(Optional.some) + [nil], id: \.self) { mode in
                // nil is Notes: it keeps the tab's maths mode (for angles) and swaps the keypad for a notebook.
                let selected = mode == nil ? tab.showNotes : !tab.showNotes && tab.mode == mode
                Button {
                    withAnimation(Self.switchAnimation) {
                        if let mode { tab.showNotes = false; tab.mode = mode } else { tab.showNotes = true; tab.showHistory = false }
                    }
                } label: {
                    Text(mode?.title ?? "Notes")
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? palette.text : palette.secondaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background {
                            if selected {
                                Capsule().fill(palette.numberKey)
                                    .overlay(Capsule().strokeBorder(palette.accent.opacity(0.7), lineWidth: 1))
                                    .matchedGeometryEffect(id: "mode", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(palette.functionKey))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mode")
    }
}

struct ToastView: View {
    let message: String
    let palette: Palette

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accent)
            Text(message).font(.system(size: 13, weight: .medium)).foregroundStyle(palette.text)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(palette.surface))
        .overlay(Capsule().strokeBorder(palette.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
    }
}

/// Hands back an NSView sized and placed like the view it's the background of.
struct ViewGrabber: NSViewRepresentable {
    let onView: (NSView) -> Void
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { onView(view) }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Hands back the NSWindow a view lives in.
struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { if let w = view.window { onWindow(w) } }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Animates a window's frame by setting it every display frame. AppKit's own animated resize
/// (`animator().setFrame`) stretches a snapshot of the old contents, which squashed and shifted
/// the whole calculator mid-animation; here every step is a real layout, so nothing moves.
@MainActor
enum WindowResizer {
    private static var timer: Timer?

    static func animate(_ window: NSWindow, to target: NSRect, duration: Double,
                        completion: @escaping @MainActor () -> Void) {
        timer?.invalidate()
        let start = window.frame, began = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { timer in
            MainActor.assumeIsolated {
                let p = min(1, (CACurrentMediaTime() - began) / duration)
                let e = p < 0.5 ? 2 * p * p : 1 - pow(-2 * p + 2, 2) / 2   // ease in-out
                func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { (a + (b - a) * e).rounded() }
                window.setFrame(NSRect(x: mix(start.minX, target.minX), y: mix(start.minY, target.minY),
                                       width: mix(start.width, target.width), height: mix(start.height, target.height)),
                                display: true)
                if p >= 1 { timer.invalidate(); Self.timer = nil; completion() }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}
