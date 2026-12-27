// Power-flow Sankey diagram, ported from ClearPower's SankeyView.swift + Glyphs.swift.
import SwiftUI
import MechrevoKit

extension RGB {
    func color(_ alpha: Double = 1) -> Color { Color(red: r, green: g, blue: b, opacity: alpha) }
}

func roundRectPath(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path {
    let rr = min(r, h / 2, w / 2)
    return Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: rr)
}

enum ToolboxGlyphs {
    struct Shape { var stroke = Path(); var fill = Path() }
    static func rr(_ p: inout Path, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) {
        p.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h),
                         cornerSize: CGSize(width: min(r, h / 2, w / 2), height: min(r, h / 2, w / 2)))
    }
    static func line(_ p: inout Path, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
        p.move(to: CGPoint(x: x0, y: y0)); p.addLine(to: CGPoint(x: x1, y: y1))
    }
    static func rect(_ p: inout Path, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        p.addRect(CGRect(x: x, y: y, width: w, height: h))
    }
    static func circle(_ p: inout Path, _ cx: Double, _ cy: Double, _ r: Double) {
        p.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
    }
    static func shape(_ id: String, cx: Double, cy: Double) -> Shape {
        var s = Shape()
        switch id {
        case "adapter":
            line(&s.stroke, cx - 3, cy - 7, cx - 3, cy - 3)
            line(&s.stroke, cx + 3, cy - 7, cx + 3, cy - 3)
            rr(&s.stroke, cx - 6, cy - 3, 12, 7, 2.5)
            line(&s.stroke, cx, cy + 4, cx, cy + 7.5)
        case "battery", "batchg":
            rr(&s.stroke, cx - 7.5, cy - 4, 13, 8, 1.5)
            rect(&s.fill, cx + 6, cy - 2, 2, 4)
            rr(&s.fill, cx - 5.5, cy - 2, 6.5, 4, 0.8)
        case "pc":
            rr(&s.stroke, cx - 6, cy - 5.5, 12, 8, 1.2)
            line(&s.stroke, cx - 8, cy + 5, cx + 8, cy + 5)
        case "cpu":
            rr(&s.stroke, cx - 5, cy - 5, 10, 10, 1.8)
            rect(&s.fill, cx - 2.2, cy - 2.2, 4.4, 4.4)
            for d in [-3.0, 0, 3] {
                line(&s.stroke, cx + d, cy - 7.5, cx + d, cy - 5)
                line(&s.stroke, cx + d, cy + 5, cx + d, cy + 7.5)
                line(&s.stroke, cx - 7.5, cy + d, cx - 5, cy + d)
                line(&s.stroke, cx + 5, cy + d, cx + 7.5, cy + d)
            }
        case "soc":
            rr(&s.stroke, cx - 6.5, cy - 6.5, 13, 13, 2.2)
            for (dx, dy) in [(-4.0, -4.0), (1, -4), (-4, 1), (1, 1)] { rect(&s.fill, cx + dx, cy + dy, 3, 3) }
        case "gpu":
            rr(&s.stroke, cx - 6.5, cy - 6.5, 13, 13, 2.2)
            var tri = Path()
            tri.move(to: CGPoint(x: cx, y: cy - 3.6)); tri.addLine(to: CGPoint(x: cx + 3.8, y: cy + 3))
            tri.addLine(to: CGPoint(x: cx - 3.8, y: cy + 3)); tri.closeSubpath()
            s.fill.addPath(tri)
            for d in [-3.0, 3] {
                line(&s.stroke, cx + d, cy - 8, cx + d, cy - 6.5); line(&s.stroke, cx + d, cy + 6.5, cx + d, cy + 8)
                line(&s.stroke, cx - 8, cy + d, cx - 6.5, cy + d); line(&s.stroke, cx + 6.5, cy + d, cx + 8, cy + d)
            }
        case "mem":
            rr(&s.stroke, cx - 8, cy - 4, 16, 8, 1)
            for d in [-6.5, -2.5, 1.5, 5.5] { rect(&s.fill, cx + d, cy - 2, 2.2, 3) }
            line(&s.stroke, cx - 8, cy + 4, cx - 1, cy + 4); line(&s.stroke, cx + 1, cy + 4, cx + 8, cy + 4)
            line(&s.stroke, cx - 1, cy + 4, cx - 1, cy + 5.5); line(&s.stroke, cx + 1, cy + 4, cx + 1, cy + 5.5)
        case "disp":
            rr(&s.stroke, cx - 7.5, cy - 6, 15, 10, 1.5)
            line(&s.stroke, cx, cy + 4, cx, cy + 6.5)
            line(&s.stroke, cx - 4, cy + 6.5, cx + 4, cy + 6.5)
        default:
            for d in [-5.0, 0, 5] { circle(&s.fill, cx + d, cy, 1.6) }
        }
        return s
    }
    static func draw(_ ctx: GraphicsContext, _ id: String, cx: Double, cy: Double, color: Color) {
        let s = shape(id, cx: cx, cy: cy)
        ctx.stroke(s.stroke, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        ctx.fill(s.fill, with: .color(color))
    }
}

struct PowerFlowView: View {
    @ObservedObject var model: ToolboxSankeyModel
    @State private var hovered: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let s = model.shown {
                Text(flowStatus(s))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if s.b("on_ac") && s.s("sys_source") == "estimate" {
                    Text(L("flowAcEstimateNote"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            GeometryReader { geo in
                let W = geo.size.width, H = geo.size.height
                let graph = layoutGraph(W: W, H: H)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(LinearGradient(colors: [Color(nsColor: .controlBackgroundColor).opacity(0.55),
                                                      Color(nsColor: .controlBackgroundColor).opacity(0.25)],
                                             startPoint: .top, endPoint: .bottom))
                    Canvas(rendersAsynchronously: false) { ctx, size in
                        if let g = graph { draw(ctx, size, g) }
                    }
                    if let g = graph {
                        ForEach(g.order, id: \.self) { id in
                            let n = g.nodes[id]!
                            Color.clear
                                .contentShape(Rectangle())
                                .frame(width: n.wPx, height: n.h)
                                .offset(x: n.x, y: n.y)
                                .onHover { inside in hovered = inside ? id : (hovered == id ? nil : hovered) }
                        }
                        if let id = hovered, let n = g.nodes[id] {
                            tooltip(for: n, W: W, H: H)
                        }
                    }
                }
            }
            .frame(height: model.height)
            if let s = model.shown {
                LiveReadingsStrip(s: s).padding(.top, 2)
                EstimateBasisStrip(s: s).padding(.top, 2)
            }
        }
    }

    private func flowStatus(_ s: [String: Any]) -> String {
        let batW = s.d("bat_w", 0)
        if !s.b("on_ac") { return L("flowBatteryOnly", fmtW(max(s.d("sys_w", 0), 0))) }
        if batW < -0.05 { return L("flowAdapterDischarge", fmtW(-batW)) }
        if batW > 0.05 { return L("flowAdapterCharge", fmtW(batW)) }
        return L("flowAdapterOnly")
    }

    private func layoutGraph(W: Double, H: Double) -> SankeyGraph? {
        guard let s = model.shown, W >= 100 else { return nil }
        var g = model.model(s)
        model.layout(&g, W: W, H: H)
        return g
    }

    private func tooltip(for n: SankeyNode, W: Double, H: Double) -> some View {
        let title = "\(n.label) · \((n.approx ? "≈" : "") + fmtW(n.w))"
        let desc = L(nodeTipKey(n))
        let bubbleW = 220.0
        let above = n.y > 60
        let x = min(max(n.x + n.wPx / 2 - bubbleW / 2, 4), W - bubbleW - 4)
        return VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(desc).font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(EdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9))
        .frame(width: bubbleW, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor)).shadow(radius: 6, y: 2))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(white: 0.5, opacity: 0.35), lineWidth: 1))
        .offset(x: x, y: above ? max(n.y - 58, 0) : min(n.y + n.h + 6, H - 50))
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func bandPath(x0: Double, y0: Double, x1: Double, y1: Double, t: Double) -> Path {
        let mx = (x0 + x1) / 2
        var p = Path()
        p.move(to: CGPoint(x: x0, y: y0))
        p.addCurve(to: CGPoint(x: x1, y: y1), control1: CGPoint(x: mx, y: y0), control2: CGPoint(x: mx, y: y1))
        p.addLine(to: CGPoint(x: x1, y: y1 + t))
        p.addCurve(to: CGPoint(x: x0, y: y0 + t), control1: CGPoint(x: mx, y: y1 + t), control2: CGPoint(x: mx, y: y0 + t))
        p.closeSubpath()
        return p
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ g: SankeyGraph) {
        let W = size.width, H = size.height
        let scale = g.scale
        let fg = Color(nsColor: .labelColor)
        let sheen = model.flowAnimation && !model.reduceMotion()
        let R = 12.0, EXT = 10.0, OVERLAP = 0.35
        var clip = Path(CGRect(x: 0, y: 0, width: W, height: H))
        for id in g.order { let n = g.nodes[id]!; clip.addPath(roundRectPath(n.x, n.y, n.wPx, n.h, R)) }
        var bandCtx = ctx
        bandCtx.clip(to: clip, style: FillStyle(eoFill: true))
        bandCtx.opacity = 0.40
        var outOff: [String: Double] = [:], inOff: [String: Double] = [:]
        for id in g.order { outOff[id] = g.nodes[id]!.outOff; inOff[id] = g.nodes[id]!.inOff }
        bandCtx.drawLayer { layer in
            for f in g.flows {
                let a = g.nodes[f.a]!, b = g.nodes[f.b]!
                let t = max(f.w * scale, 2)
                let x0 = a.x + a.wPx - EXT, y0 = a.y + outOff[f.a]! - OVERLAP
                let x1 = b.x + EXT, y1 = b.y + inOff[f.b]! - OVERLAP
                let th = t + 2 * OVERLAP
                outOff[f.a]! += t
                inOff[f.b]! += t
                let path = bandPath(x0: x0, y0: y0, x1: x1, y1: y1, t: th)
                // Energy-flow bands are green: bright at the source, softer at the sink.
                let flow = SankeyPalette.flow
                let grad = Gradient(colors: [flow.color(0.95), flow.color(0.70), flow.color(0.50)])
                layer.fill(path, with: .linearGradient(grad, startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0)))
                layer.stroke(path, with: .color(Color.white.opacity(0.10)), lineWidth: 0.6)
                if sheen {
                    let pos = -0.3 + model.phase * 1.6
                    let half = 0.3
                    func tri(_ x: Double) -> Double { max(0, 1 - abs(x - pos) / half) }
                    let stops = [0, pos - half, pos, pos + half, 1].map { min(1, max(0, $0)) }.sorted()
                    let sg = Gradient(stops: stops.map { Gradient.Stop(color: Color.white.opacity(0.5 * tri($0)), location: $0) })
                    layer.fill(path, with: .linearGradient(sg, startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0)))
                }
            }
        }
        var nodeCtx = ctx
        for id in g.order {
            drawNode(&nodeCtx, g.nodes[id]!, isHovered: hovered == id, fg: fg)
        }
    }

    private func drawNode(_ ctx: inout GraphicsContext, _ n: SankeyNode, isHovered: Bool, fg: Color) {
        let card = roundRectPath(n.x, n.y, n.wPx, n.h, 12)
        // Glow: a blurred copy of the card behind it, brighter on hover.
        var glow = ctx
        glow.addFilter(.blur(radius: isHovered ? 7 : 4))
        glow.fill(card, with: .color(n.color.color(isHovered ? 0.42 : 0.22)))
        ctx.fill(card, with: .linearGradient(
            Gradient(colors: [n.color.color(isHovered ? 0.34 : 0.22), n.color.color(isHovered ? 0.20 : 0.10)]),
            startPoint: CGPoint(x: n.x, y: n.y), endPoint: CGPoint(x: n.x, y: n.y + n.h)))
        ctx.stroke(card, with: .color(n.color.color(isHovered ? 0.90 : 0.55)), lineWidth: isHovered ? 1.4 : 1)
        let inner = roundRectPath(n.x + 1, n.y + 1, n.wPx - 2, min(n.h - 2, 14), 10)
        ctx.stroke(inner, with: .color(Color.white.opacity(0.12)), lineWidth: 0.7)
        let watts = ctx.resolve(Text((n.approx ? "≈" : "") + fmtW(n.w))
            .font(.system(size: 12, weight: .bold)).foregroundColor(fg))
        let ws = watts.measure(in: CGSize(width: n.wPx - 6, height: 100))
        let name = ctx.resolve(Text(n.label).font(.system(size: 10)).foregroundColor(fg.opacity(0.75)))
        let ns = name.measure(in: CGSize(width: n.wPx - 8, height: 100))
        let glyphH = 18.0
        let cx = n.x + n.wPx / 2
        let nsH = Double(ns.height)
        let wsH = Double(ws.height)
        let glyphId = n.id == "batchg" ? "battery" : n.id
        if n.h >= glyphH + nsH + wsH + 6 {
            let top = n.y + (n.h - glyphH - nsH - wsH - 1) / 2
            ToolboxGlyphs.draw(ctx, glyphId, cx: cx, cy: top + glyphH / 2, color: n.color.color())
            ctx.draw(name, at: CGPoint(x: cx, y: top + glyphH), anchor: .top)
            ctx.draw(watts, at: CGPoint(x: cx, y: top + glyphH + nsH - 1), anchor: .top)
        } else if n.h >= glyphH + wsH + 6 {
            let top = n.y + (n.h - glyphH - wsH - 2) / 2
            ToolboxGlyphs.draw(ctx, glyphId, cx: cx, cy: top + glyphH / 2, color: n.color.color())
            ctx.draw(watts, at: CGPoint(x: cx, y: top + glyphH + 2), anchor: .top)
        } else {
            ctx.draw(watts, at: CGPoint(x: cx, y: n.y + n.h / 2), anchor: .center)
        }
    }
}
