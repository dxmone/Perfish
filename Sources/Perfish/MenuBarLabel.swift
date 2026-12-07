import SwiftUI

/// Ritas till en bild för menyraden. Utan varningar blir den en mallbild (template) som macOS
/// färgar själv; vid varning ritas den i färg med `base` som grundfärg och rött för larmande mått.
struct MenuBarLabel: View {
    let monitor: Monitor
    let metrics: [Metric]
    let style: MenuBarStyle
    var base: Color = .black
    var alerts: Set<Metric> = []

    static let alertColor = Color(red: 1, green: 0.23, blue: 0.19)

    private func color(_ m: Metric) -> Color { alerts.contains(m) ? Self.alertColor : base }

    var body: some View {
        HStack(spacing: style == .graphs ? 7 : 9) {
            ForEach(metrics) { m in
                Group {
                    switch style {
                    case .graphs: graphItem(m)
                    case .text: textItem(m)
                    }
                }
                .foregroundStyle(color(m))
            }
        }
        .frame(height: 22)
        .padding(.horizontal, 1)
    }

    // MARK: Grafer

    @ViewBuilder
    private func graphItem(_ m: Metric) -> some View {
        switch m {
        case .cpu: gauge("CPU", monitor.cpu.total, monitor.cpuHistory, color(m))
        case .gpu: gauge("GPU", monitor.gpu.utilization, monitor.gpuHistory, color(m))
        case .memory: gauge("MEM", monitor.memory.fraction, monitor.memoryHistory, color(m))
        case .network: pair("↓", monitor.net.a, "↑", monitor.net.b)
        case .disk: pair("R", monitor.disk.a, "W", monitor.disk.b)
        }
    }

    private func gauge(_ label: String, _ value: Double, _ history: [Double], _ tint: Color) -> some View {
        HStack(spacing: 3) {
            VStack(alignment: .trailing, spacing: -1) {
                Text(label).font(.system(size: 7, weight: .bold))
                Text(Fmt.percent(value)).font(.system(size: 10, weight: .semibold).monospacedDigit())
            }
            .frame(width: 26, alignment: .trailing)

            ZStack {
                RoundedRectangle(cornerRadius: 2).fill(tint.opacity(0.15))
                Sparkline(values: history.suffix(20).map { $0 }, maxValue: 1, color: tint,
                          capacity: 20, lineWidth: 1)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
            }
            .frame(width: 22, height: 15)
        }
    }

    private func pair(_ l1: String, _ v1: Double, _ l2: String, _ v2: Double) -> some View {
        VStack(alignment: .trailing, spacing: -2) {
            row(l2, v2)
            row(l1, v1)
        }
        .frame(width: 42, alignment: .trailing)
    }

    private func row(_ label: String, _ value: Double) -> some View {
        HStack(spacing: 2) {
            Text(Fmt.compactRate(value)).font(.system(size: 9, weight: .semibold).monospacedDigit())
            Text(label).font(.system(size: 8, weight: .bold))
                .frame(width: 8)
        }
    }

    // MARK: Text

    @ViewBuilder
    private func textItem(_ m: Metric) -> some View {
        let font = Font.system(size: 12, weight: .medium).monospacedDigit()
        switch m {
        case .cpu: Text("CPU \(Fmt.percent(monitor.cpu.total))").font(font).frame(minWidth: 56, alignment: .leading)
        case .gpu: Text("GPU \(Fmt.percent(monitor.gpu.utilization))").font(font).frame(minWidth: 56, alignment: .leading)
        case .memory: Text("MEM \(Fmt.percent(monitor.memory.fraction))").font(font).frame(minWidth: 60, alignment: .leading)
        case .network:
            Text("↓\(Fmt.compactRate(monitor.net.a)) ↑\(Fmt.compactRate(monitor.net.b))")
                .font(font).frame(minWidth: 84, alignment: .leading)
        case .disk:
            Text("R \(Fmt.compactRate(monitor.disk.a)) W \(Fmt.compactRate(monitor.disk.b))")
                .font(font).frame(minWidth: 90, alignment: .leading)
        }
    }
}
