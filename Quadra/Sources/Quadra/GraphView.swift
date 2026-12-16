import SwiftUI
import AppKit
import Charts
import CalcEngine

private struct PlotPoint: Identifiable {
    let id: Int
    let x: Double
    let y: Double
    let curve: Int
    let series: String
}

/// The live graph, in its own window or docked beside the calculator: follows the selected tab and redraws as you type.
struct GraphWindow: View {
    @EnvironmentObject var model: AppModel
    var docked = false

    var body: some View {
        LiveGraph(tab: model.selected, model: model, docked: docked)
            .id(model.selectedID)
            // The pop-out window grows in; the docked panel slides in from ContentView.
            .scaleEffect(appeared || docked ? 1 : 0.94)
            .opacity(appeared || docked ? 1 : 0)
            .onAppear { withAnimation(Motion.settle) { appeared = true } }
            .background(ViewGrabber { model.graphView = $0 })
    }
    @State private var appeared = false
}

private struct LiveGraph: View {
    @ObservedObject var tab: CalcTab
    @ObservedObject var model: AppModel
    let docked: Bool
    @Environment(\.colorScheme) private var scheme
    @AppStorage("graphOverlay") private var overlay = false
    /// While an expression is half-typed (e.g. "sin(") keep showing the last one that worked.
    @State private var lastGood: GraphRequest?

    private var current: GraphRequest? {
        guard tab.mode != .algebra, let input = tab.currentExpression,
              let plan = try? Calculator.graphPlan(for: input, session: tab.session) else { return nil }
        var request = GraphRequest(input: input, plan: plan, mode: tab.mode, angleMode: tab.session.angleMode)
        if overlay { request.overlays = overlays(angle: plan.context.angleMode) }
        return request
    }

    /// Every other tab with something graphable, read in this graph's angle unit so the x-axes agree.
    private func overlays(angle: AngleMode) -> [OverlayCurve] {
        model.tabs.enumerated().compactMap { i, other in
            guard other !== tab, let input = other.currentExpression,
                  let plan = try? Calculator.graphPlan(for: input, session: other.session) else { return nil }
            var ctx = plan.context
            ctx.angleMode = angle
            return OverlayCurve(label: "Tab \(i + 1): \(input)", function: Evaluator.realFunction(plan.curves[0].node, ctx))
        }
    }

    var body: some View {
        let p = Palette.current(scheme)
        let request = current ?? (tab.mode == .algebra ? nil : lastGood)
        Group {
            if let request {
                GraphView(request: request, angleMode: $tab.session.angleMode, overlay: $overlay, docked: docked)
                    // A new view for a new unit or mode, so the old x-range never draws the new curve.
                    .id("\(request.mode)|\(request.angleMode)")
            } else {
                Text(tab.mode == .algebra ? "Graphing lives in Trigonometry and Calculus modes"
                                          : "Type an expression in x to graph it")
                    .foregroundStyle(p.secondaryText)
                    .frame(minWidth: 600, maxWidth: .infinity, minHeight: 620, maxHeight: .infinity)
                    .background(p.background)
            }
        }
        .tint(p.accent)
        .onChange(of: current?.id) { if let c = current { lastGood = c } }
        .onAppear { lastGood = current }
    }
}

struct GraphView: View {
    let request: GraphRequest
    @Binding var angleMode: AngleMode
    @Binding var overlay: Bool
    let docked: Bool
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @AppStorage("graphPopOut") private var popOut = true

    @State private var xDomain: ClosedRange<Double>
    @State private var yDomain: ClosedRange<Double>
    @State private var gestureStart: (x: ClosedRange<Double>, y: ClosedRange<Double>)?
    @State private var hoverX: Double?
    @State private var snapped: SnapPoint?
    @State private var snapTargets: [SnapPoint] = []
    @State private var meets: [Meeting] = []
    @AppStorage("graphInfo") private var showInfo = false

    // Calculus extras
    @State private var showShade: Bool
    @State private var shadeA: Double
    @State private var shadeB: Double
    @State private var showTangent: Bool
    @State private var tangentX: Double

    @AppStorage("graphKeyPoints") private var showPoints = true
    @AppStorage("graphAsymptotes") private var showAsymptotes = false
    @AppStorage("graphInfoTab") private var infoTab: InfoTab = .points
    @State private var tabDirection: CGFloat = 1        // +1 moving right through the tabs, -1 left
    @State private var wave: GraphAnalysis.Wave?
    @State private var asymptotes: [GraphAnalysis.Asymptote] = []
    /// Draw-in: while `drawing`, the curves are stroked by a path trimmed to `drawProgress`.
    @State private var drawing = true
    @State private var drawProgress: CGFloat = 0
    @State private var drawToken = 0


    private var functions: [(Double) -> Double] {
        plan.curves.indices.map { plan.function($0) } + request.overlays.map(\.function)
    }
    private var labels: [String] { plan.curves.map(\.label) + request.overlays.map(\.label) }
    private var plan: Calculator.GraphPlan { request.plan }
    private var isCalculus: Bool { request.mode == .calculus }

    init(request: GraphRequest, angleMode: Binding<AngleMode>, overlay: Binding<Bool>, docked: Bool) {
        self.request = request
        _angleMode = angleMode
        _overlay = overlay
        self.docked = docked
        let plan = request.plan

        let x = Self.initialXDomain(plan: plan, mode: request.mode, angle: request.angleMode)
        _xDomain = State(initialValue: x)
        _yDomain = State(initialValue: Self.autoYDomain(plan.curves.indices.map { plan.function($0) }, x))
        _showShade = State(initialValue: plan.shade != nil)
        _shadeA = State(initialValue: plan.shade?.lowerBound ?? 0)
        _shadeB = State(initialValue: plan.shade?.upperBound ?? 1)
        _showTangent = State(initialValue: plan.tangentAt != nil)
        _tangentX = State(initialValue: plan.tangentAt ?? (x.lowerBound + x.upperBound) / 2)
    }

    var body: some View {
        let p = Palette.current(scheme)
        VStack(spacing: 0) {
            header(p)
            chart(p, meets: meets)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .overlay(alignment: .bottom) {
                    if showInfo {
                        infoCard(p)
                            .padding(.horizontal, 28)
                            .padding(.bottom, 40)
                            .transition(.panel(.bottom))
                    }
                }
        }
        .frame(minWidth: 600, idealWidth: 760, minHeight: 480, idealHeight: 720)
        .background(p.background)
        .task(id: "\(request.id)|\(xDomain)|\(overlay)|\(showPoints)|\(showAsymptotes)") {
            // Points the cursor locks onto; recomputed shortly after the view stops moving.
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled else { return }
            meets = meetings
            snapTargets = computeSnapTargets()
            asymptotes = showAsymptotes ? GraphAnalysis.asymptotes(of: plan.curves[0].node, plan.context, in: xDomain) : []
        }
        .onAppear { startDraw() }
        .task(id: request.id) {
            // Wait for a pause in typing, then run the period scan off the main thread.
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            let node = plan.curves[0].node, ctx = plan.context
            let result = await Task.detached { GraphAnalysis.wave(of: node, ctx) }.value
            if !Task.isCancelled { wave = result }
        }
        .onChange(of: request.id) {
            startDraw()
            showShade = plan.shade != nil
            if let s = plan.shade { shadeA = s.lowerBound; shadeB = s.upperBound }
            showTangent = plan.tangentAt != nil
            if let t = plan.tangentAt { tangentX = t }
        }
    }

    // MARK: Header

    private func header(_ p: Palette) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(request.input)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(p.text)
                    .lineLimit(1)
                HStack(spacing: 14) {
                    ForEach(labels.indices, id: \.self) { i in
                        HStack(spacing: 5) {
                            Capsule().fill(color(i, p)).frame(width: 14, height: 3)
                            Text(labels[i])
                                .font(.system(size: 12))
                                .foregroundStyle(p.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    if request.mode == .trigonometry {
                        Text(request.angleMode == .degrees ? "x in degrees" : "x in radians")
                            .font(.system(size: 12))
                            .foregroundStyle(p.secondaryText)
                    }
                }
            }
            Spacer()
            HStack(spacing: 4) {
                iconButton("minus.magnifyingglass", "Zoom out (⌘−)", p) { zoom(by: 1.5) }
                    .keyboardShortcut("-", modifiers: .command)
                iconButton("plus.magnifyingglass", "Zoom in (⌘+)", p) { zoom(by: 1 / 1.5) }
                    .keyboardShortcut("=", modifiers: .command)
                iconButton("arrow.counterclockwise", "Reset view (⌘0)", p) { resetView() }
                    .keyboardShortcut("0", modifiers: .command)
                iconButton("info.circle", showInfo ? "Hide graph info (⌘I)" : "Show graph info (⌘I)",
                           p, active: showInfo) { withAnimation(Motion.move) { showInfo.toggle() } }
                    .keyboardShortcut("i", modifiers: .command)
                iconButton(docked ? "macwindow.on.rectangle" : "sidebar.right",
                           docked ? "Pop out into its own window" : "Dock beside the calculator", p) { toggleDock() }
                if docked {
                    iconButton("xmark", "Hide graph (⌘G)", p) { model.showDockedGraph = false }
                }
            }
        }
        .padding(16)
    }

    private func toggleDock() {
        popOut = docked
        if docked {
            model.showDockedGraph = false
            openWindow(id: "graph")
        } else {
            dismissWindow(id: "graph")
            model.showDockedGraph = true
        }
    }

    private func iconButton(_ name: String, _ help: String, _ p: Palette, active: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 26)
                .background(Capsule().fill(active ? p.accent : p.functionKey))
        }
        .buttonStyle(.plain)
        .foregroundStyle(active ? p.onAccent : p.text)
        .help(help)
    }

    private static let overlayDefaults = [Color(hex: 0x6A9BCC), Color(hex: 0x8FB573), Color(hex: 0xC48BC4)]
    private static let asymptoteDefault = Color(hex: 0xD9A441)


    private func color(_ index: Int, _ p: Palette) -> Color {
        if index == 0 { return p.accent }
        let k = (index - 1) % 3
        return Self.overlayDefaults[k]
    }
    private func asymptoteColor(_ p: Palette) -> Color { Self.asymptoteDefault }
    private func pointColor(_ p: Palette) -> Color { p.text }
    private func plotBackground(_ p: Palette) -> Color { p.surface.opacity(0.5) }

    // MARK: Draw-in animation

    /// Pen-stroke each curve from left to right across the current frame.
    private func startDraw() {
        drawToken += 1
        let token = drawToken
        drawing = true
        drawProgress = 0
        DispatchQueue.main.async {
            withAnimation(Motion.draw) {
                drawProgress = 1
            } completion: {
                if token == drawToken { drawing = false }   // a newer sweep may have started
            }
        }
    }

    /// The curves as trimmed paths in plot coordinates, used only while drawing in.
    private func sweep(_ points: [PlotPoint], proxy: ChartProxy, p: Palette) -> some View {
        let ySpan = yDomain.upperBound - yDomain.lowerBound
        let lo = yDomain.lowerBound - ySpan * 0.1, hi = yDomain.upperBound + ySpan * 0.1
        let curves = Dictionary(grouping: points, by: \.curve).sorted { $0.key > $1.key }
        return ZStack {
            ForEach(curves, id: \.key) { c, pts in
                Path { path in
                    var series: String?
                    for pt in pts {
                        // Keep off-screen spikes short so the trim moves at an even pace across the frame.
                        guard let x = proxy.position(forX: pt.x),
                              let y = proxy.position(forY: min(max(pt.y, lo), hi)) else { continue }
                        if pt.series != series { path.move(to: CGPoint(x: x, y: y)); series = pt.series }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                }
                .trim(from: 0, to: drawProgress)
                .stroke(color(c, p), style: StrokeStyle(lineWidth: c == 0 ? 2.5 : 2, lineCap: .round, lineJoin: .round))
            }
        }
    }

    // MARK: Chart

    private func samples() -> [PlotPoint] {
        var points: [PlotPoint] = []
        let n = 700
        let span = xDomain.upperBound - xDomain.lowerBound
        let ySpan = yDomain.upperBound - yDomain.lowerBound
        var id = 0
        for (c, f) in functions.enumerated() {
            var segment = 0
            var previous: Double?
            for k in 0...n {
                let x = xDomain.lowerBound + span * Double(k) / Double(n)
                let y = f(x)
                guard y.isFinite, abs(y) < 1e12 else {
                    if previous != nil { segment += 1 }
                    previous = nil
                    continue
                }
                // Break the line across poles (e.g. tan) instead of drawing a vertical streak.
                if let prev = previous, abs(y - prev) > ySpan * 4, (y > 0) != (prev > 0) {
                    segment += 1
                }
                let clamped = min(max(y, yDomain.lowerBound - ySpan * 5), yDomain.upperBound + ySpan * 5)
                points.append(PlotPoint(id: id, x: x, y: clamped, curve: c, series: "\(c)-\(segment)"))
                id += 1
                previous = y
            }
        }
        return points
    }

    private func shadePoints() -> [PlotPoint] {
        guard showShade, let f = functions.first else { return [] }
        let lo = min(shadeA, shadeB), hi = max(shadeA, shadeB)
        guard hi > lo else { return [] }
        let n = 300
        return (0...n).compactMap { k in
            let x = lo + (hi - lo) * Double(k) / Double(n)
            let y = f(x)
            guard y.isFinite else { return nil }
            return PlotPoint(id: k, x: x, y: y, curve: 0, series: "shade")
        }
    }

    private var slope: Double? {
        guard showTangent, let node = plan.curves.first?.node,
              let d = try? Calculus.derivative(node, at: Complex(tangentX), plan.context), d.isReal, d.re.isFinite
        else { return nil }
        return d.re
    }

    private var integralValue: Double? {
        guard showShade, let node = plan.curves.first?.node,
              let v = try? Calculus.integrate(node, from: shadeA, to: shadeB, plan.context), v.isReal
        else { return nil }
        return v.re
    }

    private func chart(_ p: Palette, meets: [Meeting]) -> some View {
        let points = samples()
        let shade = shadePoints()
        let tangentY = functions.first?(tangentX)
        let m = slope

        return Chart {
            RuleMark(y: .value("y-axis", 0)).foregroundStyle(p.secondaryText.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
            RuleMark(x: .value("x-axis", 0)).foregroundStyle(p.secondaryText.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))

            ForEach(shade) { pt in
                AreaMark(x: .value("x", pt.x), yStart: .value("0", 0), yEnd: .value("f", pt.y), series: .value("s", "shade"))
                    .foregroundStyle(p.accent.opacity(0.22))
            }

            ForEach(drawing ? [] : points) { pt in
                LineMark(x: .value("x", pt.x), y: .value("y", pt.y), series: .value("series", pt.series))
                    .foregroundStyle(color(pt.curve, p))
                    .lineStyle(StrokeStyle(lineWidth: pt.curve == 0 ? 2.5 : 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.linear)
            }

            if let m, let y0 = tangentY, y0.isFinite {
                let x1 = xDomain.lowerBound, x2 = xDomain.upperBound
                LineMark(x: .value("x", x1), y: .value("y", y0 + m * (x1 - tangentX)), series: .value("series", "tangent"))
                    .foregroundStyle(p.text.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                LineMark(x: .value("x", x2), y: .value("y", y0 + m * (x2 - tangentX)), series: .value("series", "tangent"))
                    .foregroundStyle(p.text.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                PointMark(x: .value("x", tangentX), y: .value("y", y0))
                    .foregroundStyle(p.accent)
                    .symbolSize(70)
            }

            if showPoints, let f = functions.first {
                ForEach(keyXs, id: \.self) { x in
                    let y = f(x)
                    if y.isFinite, yDomain.contains(y) {
                        RuleMark(x: .value("x", x), yStart: .value("0", 0), yEnd: .value("y", y))
                            .foregroundStyle(p.secondaryText.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                        PointMark(x: .value("x", x), y: .value("y", y))
                            .foregroundStyle(pointColor(p))
                            .symbolSize(30)
                    }
                }
            }

            ForEach(meets) { m in
                ForEach(m.points, id: \.x) { pt in
                    if yDomain.contains(pt.y) {
                        PointMark(x: .value("x", pt.x), y: .value("y", pt.y))
                            .symbol(.circle.strokeBorder(lineWidth: 2))
                            .foregroundStyle(color(m.curve, p))
                            .symbolSize(90)
                    }
                }
            }

            if let s = snapped {
                PointMark(x: .value("x", s.x), y: .value("y", s.y))
                    .foregroundStyle(color(s.curve, p))
                    .symbolSize(110)
                    .annotation(position: .top, alignment: .center, spacing: 8) {
                        SnapLabel(text: "(\(xText(s.x)), \(fmt(s.y)))", kind: s.kind, accent: color(s.curve, p), palette: p)
                            .id("\(s.x)|\(s.y)|\(s.curve)")
                    }
            } else if let hx = hoverX {
                RuleMark(x: .value("hover", hx))
                    .foregroundStyle(p.secondaryText.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                if let y = functions.first?(hx), y.isFinite, yDomain.contains(y) {
                    PointMark(x: .value("x", hx), y: .value("y", y))
                        .foregroundStyle(p.accent)
                        .symbolSize(40)
                }
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yDomain)
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 9)) { _ in
                AxisGridLine().foregroundStyle(p.border.opacity(0.6))
                AxisValueLabel().foregroundStyle(p.secondaryText)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 7)) { _ in
                AxisGridLine().foregroundStyle(p.border.opacity(0.6))
                AxisValueLabel().foregroundStyle(p.secondaryText)
            }
        }
        .chartPlotStyle { plot in
            plot.background(plotBackground(p)).clipped()
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                let frame = proxy.plotFrame.map { geo[$0] } ?? .zero
                if drawing {
                    sweep(points, proxy: proxy, p: p)
                        .frame(width: frame.width, height: frame.height)
                        .clipped()
                        .position(x: frame.midX, y: frame.midY)
                        .allowsHitTesting(false)
                }
                if showAsymptotes {
                    AsymptoteLayer(lines: asymptoteLines(proxy, size: frame.size), color: asymptoteColor(p), palette: p)
                        .frame(width: frame.width, height: frame.height)
                        .clipped()
                        .position(x: frame.midX, y: frame.midY)
                        .allowsHitTesting(false)
                }
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(panGesture(plotSize: frame.size))
                    .simultaneousGesture(zoomGesture())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            let x = location.x - frame.minX
                            hoverX = proxy.value(atX: x, as: Double.self)
                            snapped = nearestSnap(to: location, proxy: proxy, plot: frame)
                        case .ended:
                            hoverX = nil
                            snapped = nil
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if snapped == nil, let hx = hoverX, let y = functions.first?(hx) {
                            Text("x = \(fmt(hx))    y = \(y.isFinite ? fmt(y) : "undefined")")
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundStyle(p.text)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Capsule().fill(p.surface.opacity(0.95)))
                                .overlay(Capsule().strokeBorder(p.border))
                                .padding(.leading, frame.minX + 8)
                                .padding(.top, frame.minY + 8)
                                .allowsHitTesting(false)
                        }
                    }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Text(showInfo ? "" : "Drag to pan · pinch or ⌘± to zoom")
                .font(.system(size: 11))
                .foregroundStyle(p.secondaryText.opacity(0.8))
                .padding(.trailing, 8)
                .padding(.bottom, 30)
                .allowsHitTesting(false)
        }
    }

    // MARK: Calculus controls

    private func calculusControls(_ p: Palette) -> some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Shade integral", isOn: $showShade.animation(Motion.fade))
                    .toggleStyle(.switch).controlSize(.small)
                HStack(spacing: 6) {
                    Text("from").foregroundStyle(p.secondaryText)
                    numberField($shadeA)
                    Text("to").foregroundStyle(p.secondaryText)
                    numberField($shadeB)
                }
                .disabled(!showShade)
                Text(showShade ? "∫ f(x) dx = \(integralValue.map(fmt) ?? "—")" : " ")
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(p.accent)
                    .popIn("\(request.id)|\(shadeA)|\(shadeB)", anchor: .leading)
            }
            Divider().frame(height: 70)
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Tangent line", isOn: $showTangent.animation(Motion.fade))
                    .toggleStyle(.switch).controlSize(.small)
                HStack(spacing: 6) {
                    Text("at x =").foregroundStyle(p.secondaryText)
                    numberField($tangentX)
                    Slider(value: $tangentX, in: xDomain)
                        .frame(minWidth: 140)
                }
                .disabled(!showTangent)
                Group {
                    if showTangent, let m = slope, let y0 = functions.first?(tangentX), y0.isFinite {
                        Text("slope = \(fmt(m))    y = \(fmt(m))x \(signed(y0 - m * tangentX))")
                    } else if showTangent {
                        Text("No tangent at this point")
                    } else {
                        Text(" ")
                    }
                }
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(p.text)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
    }

    // MARK: Info panel

    private var degrees: Bool { plan.context.angleMode == .degrees }

    /// Evenly spaced x values in view: π/2 (or 90°) steps for trig graphs, whole numbers otherwise.
    private var keyXs: [Double] {
        var step: Double = request.mode == .trigonometry ? (degrees ? 90 : .pi / 2) : 1
        let span = xDomain.upperBound - xDomain.lowerBound
        while span / step > 12 { step *= 2 }
        while span / step < 4 { step /= 2 }
        let first = (xDomain.lowerBound / step).rounded(.up), last = (xDomain.upperBound / step).rounded(.down)
        guard first <= last else { return [] }
        return stride(from: first, through: last, by: 1).map { $0 * step }
    }

    private func xText(_ x: Double) -> String {
        request.mode == .trigonometry ? GraphAnalysis.piText(x, degrees: degrees) : fmt(x)
    }

    /// Where each overlaid tab's curve meets this tab's main curve, within the visible x-range.
    private struct Meeting: Identifiable {
        let id: Int
        let curve: Int
        let label: String
        let points: [(x: Double, y: Double)]
        let same: Bool
    }

    private var meetings: [Meeting] {
        guard overlay, let f = functions.first else { return [] }
        return request.overlays.enumerated().map { j, o in
            let xs = GraphAnalysis.intersections(f, o.function, in: xDomain)
            return Meeting(id: j, curve: plan.curves.count + j, label: o.label,
                           points: (xs ?? []).map { ($0, f($0)) }.filter { $0.1.isFinite }, same: xs == nil)
        }
    }

    private func meetingText(_ m: Meeting) -> String {
        if m.same { return "same curve as this tab" }
        if m.points.isEmpty { return "doesn't meet this graph in view" }
        let shown = m.points.prefix(4).map { "(\(xText($0.x)), \(fmt($0.y)))" }.joined(separator: ", ")
        let more = m.points.count > 4 ? " +\(m.points.count - 4) more" : ""
        return "meets at \(shown)\(more)"
    }

    // MARK: Info card

    enum InfoTab: String, CaseIterable {
        case points = "Key points", overlay = "Overlay", asymptotes = "Asymptotes", calculus = "Calculus"
    }

    private var visibleTabs: [InfoTab] { InfoTab.allCases.filter { $0 != .calculus || isCalculus } }
    private var tabNow: InfoTab { visibleTabs.contains(infoTab) ? infoTab : .points }

    private func featureOn(_ t: InfoTab) -> Bool {
        switch t {
        case .points: showPoints
        case .overlay: overlay
        case .asymptotes: showAsymptotes
        case .calculus: showShade || showTangent
        }
    }

    /// Opening a feature's tab turns that feature on; its switch inside the tab turns it off again.
    /// One curve (Motion.move) for everything a tab switch moves: the pill, the card's height and the content fade.
    private func select(_ t: InfoTab) {
        guard t != tabNow else { return }
        let tabs = visibleTabs
        tabDirection = (tabs.firstIndex(of: t) ?? 0) >= (tabs.firstIndex(of: tabNow) ?? 0) ? 1 : -1
        withAnimation(Motion.move) {
            infoTab = t
            switch t {
            case .points: showPoints = true
            case .overlay: overlay = true
            case .asymptotes: showAsymptotes = true
            default: break
            }
        }
    }

    /// Info and controls in a card floating over the graph, shown with the ⓘ button.
    private func infoCard(_ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if wave != nil || request.mode == .trigonometry { summaryRow(p) }
            HStack(spacing: 8) {
                tabBar(p)
                iconButton("xmark", "Hide graph info (⌘I)", p) { withAnimation(Motion.move) { showInfo = false } }
            }
            // A ZStack so the outgoing and incoming tabs overlap while they crossfade; in the VStack
            // they stacked, so the card briefly grew to both heights and the tab row jumped.
            ZStack(alignment: .topLeading) {
                tabContent(tabNow, p)
                    .id(tabNow)
                    // The new tab drifts in a few points from the side you moved toward while the old
                    // one fades straight out, so the content follows the pill instead of blinking.
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(x: 14 * tabDirection))
                            .animation(Motion.move.delay(0.06)),
                        removal: .opacity.animation(Motion.exit)))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
        .font(.system(size: 13))
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(p.surface.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(p.border))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }

    private func summaryRow(_ p: Palette) -> some View {
        HStack(spacing: 22) {
            if let w = wave {
                stat("Period", GraphAnalysis.piText(w.period, degrees: degrees), p)
                stat("Amplitude", w.amplitude.map(fmt) ?? "none", p)
                if let s = w.phaseShift {
                    let size = GraphAnalysis.piText(abs(s), degrees: degrees)
                    stat("Phase shift", s == 0 ? "none" : "\(size) \(s > 0 ? "right" : "left")", p)
                }
                stat("Midline", w.midline.map { "y = \(fmt($0))" } ?? "none", p)
            }
            Spacer(minLength: 0)
            if request.mode == .trigonometry {
                Picker("Angle unit", selection: $angleMode) {
                    Text("RAD").tag(AngleMode.radians)
                    Text("DEG").tag(AngleMode.degrees)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Radians or degrees (⇧⌘D); also changes the calculator tab")
            }
        }
    }

    /// Named tabs in the same style as the calculator's mode picker.
    private func tabBar(_ p: Palette) -> some View {
        let tabs = visibleTabs
        let index = CGFloat(tabs.firstIndex(of: tabNow) ?? 0)
        return HStack(spacing: 4) {
            ForEach(tabs, id: \.self) { t in
                let selected = tabNow == t
                Button { select(t) } label: {
                    HStack(spacing: 5) {
                        Text(t.rawValue)
                        if featureOn(t) {
                            Circle().fill(p.accent).frame(width: 5, height: 5)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    // Same weight on every tab, so labels don't change width (and shift) as the selection moves.
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(selected ? p.text : p.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        // One pill that slides between equal-width slots, rather than a matched-geometry pill
        // that left a ghost trailing across the tabs it passed.
        .background(alignment: .leading) {
            GeometryReader { g in
                let w = (g.size.width - 4 * CGFloat(tabs.count - 1)) / CGFloat(tabs.count)
                Capsule().fill(p.numberKey)
                    .overlay(Capsule().strokeBorder(p.accent.opacity(0.7), lineWidth: 1))
                    .frame(width: w, height: 28)
                    .offset(x: index * (w + 4))
            }
        }
        .padding(3)
        .background(Capsule().fill(p.functionKey))
    }

    private func featureHeader(_ text: String, _ isOn: Binding<Bool>, _ p: Palette) -> some View {
        HStack {
            Text(text).foregroundStyle(p.secondaryText)
            Spacer(minLength: 8)
            Toggle("Show on graph", isOn: isOn.animation(Motion.fade))
                .toggleStyle(.switch).controlSize(.small)
        }
    }

    @ViewBuilder
    private func tabContent(_ t: InfoTab, _ p: Palette) -> some View {
        switch t {
        case .points:
            VStack(alignment: .leading, spacing: 10) {
                featureHeader("Evenly spaced points on the curve, with their values", $showPoints, p)
                if showPoints, let f = functions.first {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 3) {
                            GridRow {
                                Text("x").foregroundStyle(p.secondaryText)
                                ForEach(keyXs, id: \.self) { Text(xText($0)) }
                            }
                            GridRow {
                                Text("y").foregroundStyle(p.secondaryText)
                                ForEach(Array(keyXs.enumerated()), id: \.element) { i, x in
                                    let y = f(x)
                                    Text(y.isFinite ? fmt(y) : "—")
                                        .popIn(request.id, delay: Double(i) * 0.025, anchor: .trailing)
                                }
                            }
                        }
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(p.text)
                    }
                }
            }
        case .overlay:
            VStack(alignment: .leading, spacing: 8) {
                featureHeader("Draw your other tabs' graphs on this one", $overlay, p)
                if overlay {
                    if meets.isEmpty {
                        Text("No other tabs have an expression to overlay yet").foregroundStyle(p.secondaryText)
                    }
                    CappedScroll(maxHeight: 150) {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(meets) { m in
                                HStack(spacing: 6) {
                                    Capsule().fill(color(m.curve, p)).frame(width: 14, height: 3)
                                    Text(m.label).foregroundStyle(p.text).lineLimit(1).frame(maxWidth: 200, alignment: .leading)
                                    Text(meetingText(m)).foregroundStyle(p.accent).lineLimit(1)
                                        .popIn(request.id, anchor: .leading)
                                }
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                            }
                        }
                    }
                }
            }
        case .asymptotes:
            VStack(alignment: .leading, spacing: 8) {
                featureHeader("Lines the graph gets close to but never reaches", $showAsymptotes, p)
                if showAsymptotes {
                    if asymptotes.isEmpty {
                        Text("No asymptotes in view").foregroundStyle(p.secondaryText)
                    }
                    CappedScroll(maxHeight: 200) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(asymptotes) { a in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 8) {
                                        Text(a.equation)
                                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(asymptoteColor(p))
                                            .popIn(request.id, anchor: .leading)
                                        Text(a.kind == .vertical ? "vertical" : a.kind == .horizontal ? "horizontal \(a.side)" : "slant \(a.side)")
                                            .font(.system(size: 11))
                                            .foregroundStyle(p.secondaryText)
                                    }
                                    ForEach(Array(a.steps.enumerated()), id: \.offset) { i, step in
                                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                                            Text("\(i + 1).").foregroundStyle(p.secondaryText).frame(width: 16, alignment: .trailing)
                                            Text(step).foregroundStyle(p.text).fixedSize(horizontal: false, vertical: true)
                                        }
                                        .font(.system(size: 12).monospacedDigit())
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        case .calculus:
            calculusControls(p)
        }
    }

    /// Screen lines for the asymptotes, in plot coordinates.
    private func asymptoteLines(_ proxy: ChartProxy, size: CGSize) -> [AsymptoteLayer.Line] {
        var out: [AsymptoteLayer.Line] = []
        for a in asymptotes {
            if a.kind == .vertical {
                for x in a.xs {
                    guard let px = proxy.position(forX: x) else { continue }
                    out.append(.init(id: "v\(x)", from: CGPoint(x: px, y: 0), to: CGPoint(x: px, y: size.height),
                                     label: "x = \(xText(x))", labelAt: 0.05))
                }
            } else {
                let x0 = xDomain.lowerBound, x1 = xDomain.upperBound
                guard let a0 = proxy.position(forX: x0), let a1 = proxy.position(forX: x1),
                      let b0 = proxy.position(forY: a.slope * x0 + a.intercept),
                      let b1 = proxy.position(forY: a.slope * x1 + a.intercept) else { continue }
                out.append(.init(id: a.id, from: CGPoint(x: a0, y: b0), to: CGPoint(x: a1, y: b1),
                                 label: a.equation, labelAt: 0.88))
            }
        }
        return out
    }

    // MARK: Snapping

    /// A point the hover cursor locks onto, like a root, peak or meeting point.
    private struct SnapPoint: Equatable {
        let x: Double
        let y: Double
        let curve: Int
        let kind: String
    }

    private func computeSnapTargets() -> [SnapPoint] {
        var out: [SnapPoint] = []
        let zero: (Double) -> Double = { _ in 0 }
        for (c, f) in functions.enumerated() {
            func add(_ x: Double, _ kind: String) {
                let y = f(x)
                if y.isFinite, xDomain.contains(x) { out.append(SnapPoint(x: x, y: abs(y) < 1e-9 ? 0 : y, curve: c, kind: kind)) }
            }
            for r in GraphAnalysis.intersections(f, zero, in: xDomain) ?? [] { add(r, "x-intercept") }
            for t in GraphAnalysis.turningPoints(f, in: xDomain) { add(t.x, t.isMax ? "maximum" : "minimum") }
            add(0, "y-intercept")
        }
        if showPoints, let f = functions.first {
            for x in keyXs where !out.contains(where: { $0.curve == 0 && abs($0.x - x) < 1e-9 }) {
                let y = f(x)
                if y.isFinite { out.append(SnapPoint(x: x, y: y, curve: 0, kind: "key point")) }
            }
        }
        for m in meets {
            for pt in m.points { out.append(SnapPoint(x: pt.x, y: pt.y, curve: m.curve, kind: "meets \(m.label.prefix { $0 != ":" })")) }
        }
        return out
    }

    /// The snap target nearest the cursor on screen, if it's within reach.
    private func nearestSnap(to location: CGPoint, proxy: ChartProxy, plot: CGRect) -> SnapPoint? {
        var best: (SnapPoint, CGFloat)?
        for t in snapTargets {
            guard let px = proxy.position(forX: t.x), let py = proxy.position(forY: t.y) else { continue }
            let d = hypot(plot.minX + px - location.x, plot.minY + py - location.y)
            // Ties (e.g. a meeting point that is also a root) go to the later, more specific target.
            if d < 14, d <= (best?.1 ?? .infinity) { best = (t, d) }
        }
        return best?.0
    }

    private func stat(_ title: String, _ value: String, _ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11)).foregroundStyle(p.secondaryText)
            Text(value).font(.system(size: 14, weight: .semibold).monospacedDigit()).foregroundStyle(p.accent)
                .popIn(request.id, anchor: .leading)
        }
    }

    private func numberField(_ value: Binding<Double>) -> some View {
        TextField("", value: value, format: .number.precision(.fractionLength(0...6)))
            .textFieldStyle(.roundedBorder)
            .frame(width: 80)
            .multilineTextAlignment(.trailing)
    }

    // MARK: Pan & zoom

    private func panGesture(plotSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if gestureStart == nil { gestureStart = (xDomain, yDomain) }
                guard let start = gestureStart, plotSize.width > 0, plotSize.height > 0 else { return }
                let xSpan = start.x.upperBound - start.x.lowerBound
                let ySpan = start.y.upperBound - start.y.lowerBound
                let dx = -Double(value.translation.width / plotSize.width) * xSpan
                let dy = Double(value.translation.height / plotSize.height) * ySpan
                xDomain = (start.x.lowerBound + dx)...(start.x.upperBound + dx)
                yDomain = (start.y.lowerBound + dy)...(start.y.upperBound + dy)
            }
            .onEnded { _ in gestureStart = nil }
    }

    private func zoomGesture() -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if gestureStart == nil { gestureStart = (xDomain, yDomain) }
                // macOS can report a magnification of 0 for a click; that used to zoom out 20×.
                guard let start = gestureStart, value.magnification > 0.1 else { return }
                let factor = 1 / Double(value.magnification)
                xDomain = Self.scaled(start.x, factor)
                yDomain = Self.scaled(start.y, factor)
            }
            .onEnded { _ in gestureStart = nil }
    }

    private func zoom(by factor: Double) {
        withAnimation(Motion.move) {
            xDomain = Self.scaled(xDomain, factor)
            yDomain = Self.scaled(yDomain, factor)
        }
    }

    private func resetView() {
        let x = Self.initialXDomain(plan: plan, mode: request.mode, angle: request.angleMode)
        withAnimation(Motion.move) {
            xDomain = x
            yDomain = Self.autoYDomain(functions, x)
        }
    }

    private static func scaled(_ r: ClosedRange<Double>, _ factor: Double) -> ClosedRange<Double> {
        let c = (r.lowerBound + r.upperBound) / 2
        let half = max((r.upperBound - r.lowerBound) / 2 * factor, 1e-9)
        return (c - half)...(c + half)
    }

    // MARK: Initial view

    static func initialXDomain(plan: Calculator.GraphPlan, mode: CalcMode, angle: AngleMode) -> ClosedRange<Double> {
        if let s = plan.shade {
            let width = max(4, (s.upperBound - s.lowerBound) * 2.2)
            let c = (s.lowerBound + s.upperBound) / 2
            return (c - width / 2)...(c + width / 2)
        }
        if let t = plan.tangentAt { return (t - 5)...(t + 5) }
        if mode == .trigonometry {
            return angle == .degrees ? -360...360 : -2 * .pi...2 * .pi
        }
        return -10...10
    }

    static func autoYDomain(_ fs: [(Double) -> Double], _ x: ClosedRange<Double>) -> ClosedRange<Double> {
        var ys: [Double] = []
        for f in fs {
            for k in 0...400 {
                let y = f(x.lowerBound + (x.upperBound - x.lowerBound) * Double(k) / 400)
                if y.isFinite { ys.append(y) }
            }
        }
        guard !ys.isEmpty else { return -10...10 }
        ys.sort()
        // Ignore the extreme 4% on each side so poles don't flatten everything else.
        var lo = ys[Int(Double(ys.count - 1) * 0.04)]
        var hi = ys[Int(Double(ys.count - 1) * 0.96)]
        if hi - lo < 1e-9 { lo -= 1; hi += 1 }
        // Include the x-axis when it's reasonably close.
        if lo > 0 && lo < (hi - lo) { lo = 0 }
        if hi < 0 && -hi < (hi - lo) { hi = 0 }
        let pad = (hi - lo) * 0.12
        return (lo - pad)...(hi + pad)
    }

    // MARK: Formatting

    private func fmt(_ v: Double) -> String {
        let r = (v * 1e6).rounded() / 1e6
        return NumberFormatting.format(abs(r) < 1e-9 ? 0 : r)
    }

    private func signed(_ v: Double) -> String {
        v < 0 ? "− \(fmt(-v))" : "+ \(fmt(v))"
    }
}

// MARK: - Pieces

/// The (x, y) label shown when the cursor locks onto a point; springs in each time it appears.
private struct SnapLabel: View {
    let text: String
    let kind: String
    let accent: Color
    let palette: Palette
    @State private var shown = false

    var body: some View {
        VStack(spacing: 1) {
            Text(text)
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(palette.text)
            Text(kind)
                .font(.system(size: 10))
                .foregroundStyle(accent)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.border))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
        .scaleEffect(shown ? 1 : 0.6, anchor: .bottom)
        .opacity(shown ? 1 : 0)
        .onAppear { withAnimation(Motion.settle) { shown = true } }
    }
}

/// Dashed asymptote lines that extend and fade into place when turned on.
private struct AsymptoteLayer: View {
    struct Line: Identifiable {
        let id: String
        let from: CGPoint
        let to: CGPoint
        let label: String
        let labelAt: CGFloat   // where along the line the label sits, 0…1
    }
    let lines: [Line]
    let color: Color
    let palette: Palette
    @State private var drawn: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(lines) { l in
                    Path { $0.move(to: l.from); $0.addLine(to: l.to) }
                        .trim(from: 0, to: drawn)
                        .stroke(color, style: StrokeStyle(lineWidth: 1.6, dash: [7, 5]))
                    Text(l.label)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(color)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(palette.surface.opacity(0.9)))
                        .fixedSize()
                        .position(labelPoint(l, geo.size))
                        .opacity(Double(drawn))
                }
            }
        }
        .onAppear { withAnimation(Motion.draw) { drawn = 1 } }
    }

    private func labelPoint(_ l: Line, _ size: CGSize) -> CGPoint {
        let x = l.from.x + (l.to.x - l.from.x) * l.labelAt
        let y = l.from.y + (l.to.y - l.from.y) * l.labelAt
        let side: CGFloat = l.from.x == l.to.x ? 34 : 0   // beside a vertical line, not on it
        return CGPoint(x: min(max(x + side, 40), size.width - 40), y: min(max(y - 12, 12), size.height - 12))
    }
}

/// A scroll view only as tall as its content, up to a limit. The height comes from measuring the
/// content in the same layout pass (no preference round-trip), so a newly shown tab has its real
/// height from its first frame and the card animates straight to it instead of snapping afterwards.
private struct CappedScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        CappedHeight(maxHeight: maxHeight) {
            content.hidden()                      // measured only
            ScrollView { content }
        }
    }
}

private struct CappedHeight: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: 0))
        subviews[1].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
