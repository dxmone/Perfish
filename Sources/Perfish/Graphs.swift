import SwiftUI

/// Punkter högerjusterade så att nyaste värdet alltid hamnar i högerkanten.
private func points(_ values: [Double], in size: CGSize, maxValue: Double, capacity: Int,
                    baseline: CGFloat, height: CGFloat, upward: Bool = true) -> [CGPoint] {
    guard !values.isEmpty, capacity > 1 else { return [] }
    let offset = capacity - values.count
    let step = size.width / CGFloat(capacity - 1)
    return values.enumerated().map { i, v in
        let x = CGFloat(i + offset) * step
        let h = CGFloat(min(1, max(0, v / max(maxValue, .leastNonzeroMagnitude)))) * height
        return CGPoint(x: x, y: upward ? baseline - h : baseline + h)
    }
}

private func area(_ pts: [CGPoint], baseline: CGFloat) -> Path {
    Path { p in
        guard let first = pts.first, let last = pts.last else { return }
        p.move(to: CGPoint(x: first.x, y: baseline))
        pts.forEach { p.addLine(to: $0) }
        p.addLine(to: CGPoint(x: last.x, y: baseline))
        p.closeSubpath()
    }
}

private func line(_ pts: [CGPoint]) -> Path {
    Path { p in
        guard let first = pts.first else { return }
        p.move(to: first)
        pts.dropFirst().forEach { p.addLine(to: $0) }
    }
}

struct Sparkline: View {
    var values: [Double]
    var maxValue: Double? = 1
    var color: Color
    var capacity = Monitor.historyLength
    var lineWidth: CGFloat = 1.5

    var body: some View {
        GeometryReader { geo in
            let maxV = maxValue ?? max(values.max() ?? 0, 1)
            let pts = points(values, in: geo.size, maxValue: maxV, capacity: capacity,
                             baseline: geo.size.height, height: geo.size.height)
            ZStack {
                area(pts, baseline: geo.size.height)
                    .fill(LinearGradient(colors: [color.opacity(0.45), color.opacity(0.05)],
                                         startPoint: .top, endPoint: .bottom))
                line(pts).stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
            }
        }
    }
}

/// Två serier speglade kring mittlinjen, t.ex. ned/upp eller läs/skriv.
struct MirroredSparkline: View {
    var top: [Double]
    var bottom: [Double]
    var topColor: Color
    var bottomColor: Color
    var capacity = Monitor.historyLength

    var body: some View {
        GeometryReader { geo in
            let maxV = max(top.max() ?? 0, bottom.max() ?? 0, 1024)
            let mid = geo.size.height / 2
            let t = points(top, in: geo.size, maxValue: maxV, capacity: capacity, baseline: mid, height: mid)
            let b = points(bottom, in: geo.size, maxValue: maxV, capacity: capacity, baseline: mid, height: mid, upward: false)
            ZStack {
                area(t, baseline: mid).fill(topColor.opacity(0.35))
                line(t).stroke(topColor, lineWidth: 1.3)
                area(b, baseline: mid).fill(bottomColor.opacity(0.35))
                line(b).stroke(bottomColor, lineWidth: 1.3)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: mid))
                    p.addLine(to: CGPoint(x: geo.size.width, y: mid))
                }
                .stroke(.secondary.opacity(0.3), lineWidth: 0.5)
            }
        }
    }
}

/// En stapel per kärna.
struct CoreBars: View {
    var values: [Double]
    var performanceCores: Int?
    var color: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(values.indices, id: \.self) { i in
                // På Apple Silicon kommer E-kärnorna först i listan.
                let isEfficiency = performanceCores.map { i < values.count - $0 } ?? false
                GeometryReader { geo in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 1.5).fill(.quaternary)
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(isEfficiency ? color.opacity(0.55) : color)
                            .frame(height: max(1.5, geo.size.height * values[i]))
                    }
                }
            }
        }
    }
}

/// Liten horisontell mätare.
struct Meter: View {
    var value: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color).frame(width: geo.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 4)
    }
}
