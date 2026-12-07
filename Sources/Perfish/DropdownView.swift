import SwiftUI
import AppKit

struct DropdownView: View {
    let monitor: Monitor
    @Bindable var settings: AppSettings
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 8) {
            header
            if showSettings {
                SettingsView(settings: settings, monitor: monitor) { showSettings = false }
            } else {
                CPUCard(monitor: monitor)
                GPUCard(monitor: monitor)
                MemoryCard(monitor: monitor)
                NetworkCard(monitor: monitor)
                DiskCard(monitor: monitor)
                ProcessList(monitor: monitor)
            }
            footer
        }
        .padding(12)
        .frame(width: 360)
        .onAppear { monitor.setDropdownVisible(true) }
        .onDisappear { monitor.setDropdownVisible(false) }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(monitor.cpuBrand).font(.headline)
                Text("Drifttid \(Fmt.uptime())").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showSettings.toggle()
            } label: {
                Image(systemName: showSettings ? "xmark.circle.fill" : "gearshape")
                    .font(.system(size: 14))
            }
            .buttonStyle(.borderless)
            .help(showSettings ? "Stäng inställningar" : "Inställningar")
        }
        .padding(.horizontal, 2)
    }

    private var footer: some View {
        HStack {
            Button("Aktivitetskontroll") {
                NSWorkspace.shared.openApplication(
                    at: URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"),
                    configuration: .init())
            }
            Spacer()
            Button("Avsluta Perfish") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 2)
    }
}

// MARK: - Kort

struct MetricCard<Graph: View, Details: View>: View {
    let metric: Metric
    let value: String
    var valueColor: Color = .primary
    @ViewBuilder var graph: Graph
    @ViewBuilder var details: Details

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Label(metric.title, systemImage: metric.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(metric.tint)
                Spacer()
                Text(value)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
            }
            graph.frame(height: 32)
            details
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 9).fill(.quaternary.opacity(0.6)))
    }
}

struct Stat: View {
    let label: String
    let value: String
    var color: Color? = nil

    var body: some View {
        HStack(spacing: 3) {
            if let color { Circle().fill(color).frame(width: 6, height: 6) }
            Text(label)
            Text(value).foregroundStyle(.primary)
        }
    }
}

struct CPUCard: View {
    let monitor: Monitor

    var body: some View {
        let c = monitor.cpu
        MetricCard(metric: .cpu, value: Fmt.percent(c.total),
                   valueColor: monitor.alerts.contains(.cpu) ? .red : .primary) {
            HStack(spacing: 8) {
                ZStack {
                    Sparkline(values: monitor.cpuHistory, color: .blue)
                    Sparkline(values: monitor.cpuSystemHistory, color: .red, lineWidth: 1)
                }
                CoreBars(values: c.perCore, performanceCores: monitor.coreCounts?.performance, color: .blue)
                    .frame(width: CGFloat(max(c.perCore.count, 1)) * 6)
            }
        } details: {
            HStack(spacing: 10) {
                Stat(label: "Användare", value: Fmt.percent(c.user), color: .blue)
                Stat(label: "System", value: Fmt.percent(c.system), color: .red)
                Spacer()
                if monitor.loadAverage.count == 3 {
                    Text("Last " + monitor.loadAverage.map { $0.formatted(.number.precision(.fractionLength(2))) }
                        .joined(separator: " "))
                }
            }
        }
    }
}

struct GPUCard: View {
    let monitor: Monitor

    var body: some View {
        let g = monitor.gpu
        MetricCard(metric: .gpu, value: Fmt.percent(g.utilization),
                   valueColor: monitor.alerts.contains(.gpu) ? .red : .primary) {
            Sparkline(values: monitor.gpuHistory, color: .purple)
        } details: {
            HStack(spacing: 10) {
                Stat(label: "Rendering", value: Fmt.percent(g.renderer))
                Stat(label: "Tiler", value: Fmt.percent(g.tiler))
                Spacer()
                if let info = monitor.gpuInfo, let cores = info.cores {
                    Text("\(cores) kärnor")
                }
                if g.memoryInUse > 0 { Text(Fmt.bytes(g.memoryInUse, memory: true)) }
            }
        }
    }
}

struct MemoryCard: View {
    let monitor: Monitor

    private var pressure: (text: String, color: Color) {
        switch monitor.memory.pressure {
        case 4: ("Kritiskt", .red)
        case 2: ("Ansträngt", .yellow)
        default: ("Normalt", .green)
        }
    }

    var body: some View {
        let m = monitor.memory
        MetricCard(metric: .memory,
                   value: "\(Fmt.bytes(m.used, memory: true)) / \(Fmt.bytes(m.total, memory: true))",
                   valueColor: monitor.alerts.contains(.memory) ? .red : .primary) {
            Sparkline(values: monitor.memoryHistory, color: pressure.color)
        } details: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 10) {
                    Stat(label: "Appar", value: Fmt.bytes(m.app, memory: true))
                    Stat(label: "Fast", value: Fmt.bytes(m.wired, memory: true))
                    Stat(label: "Komprim.", value: Fmt.bytes(m.compressed, memory: true))
                }
                HStack(spacing: 10) {
                    Stat(label: "Tryck", value: pressure.text, color: pressure.color)
                    Stat(label: "Cache", value: Fmt.bytes(m.cached, memory: true))
                    Stat(label: "Swap", value: Fmt.bytes(m.swapUsed, memory: true))
                }
            }
        }
    }
}

struct NetworkCard: View {
    let monitor: Monitor

    var body: some View {
        let n = monitor.net
        MetricCard(metric: .network, value: "↓ \(Fmt.rate(n.a))  ↑ \(Fmt.rate(n.b))") {
            MirroredSparkline(top: monitor.netInHistory, bottom: monitor.netOutHistory,
                              topColor: .orange, bottomColor: .teal)
        } details: {
            HStack(spacing: 10) {
                Stat(label: "Ned", value: Fmt.bytes(monitor.netTotal.a), color: .orange)
                Stat(label: "Upp", value: Fmt.bytes(monitor.netTotal.b), color: .teal)
                Spacer()
                if let iface = monitor.primaryInterface {
                    Text([iface.name, iface.ip].compactMap { $0 }.joined(separator: " · "))
                        .textSelection(.enabled)
                } else {
                    Text("Ingen anslutning")
                }
            }
        }
    }
}

struct DiskCard: View {
    let monitor: Monitor

    var body: some View {
        let d = monitor.disk
        MetricCard(metric: .disk, value: "R \(Fmt.rate(d.a))  W \(Fmt.rate(d.b))") {
            MirroredSparkline(top: monitor.diskReadHistory, bottom: monitor.diskWriteHistory,
                              topColor: .pink, bottomColor: .indigo)
        } details: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Stat(label: "Läs", value: "", color: .pink)
                    Stat(label: "Skriv", value: "", color: .indigo)
                    Spacer()
                    if let s = monitor.diskSpace {
                        Text("\(Fmt.bytes(Double(s.free))) ledigt av \(Fmt.bytes(Double(s.total)))")
                            .lineLimit(1)
                    }
                }
                if let s = monitor.diskSpace, s.total > 0 {
                    Meter(value: 1 - Double(s.free) / Double(s.total), color: .pink)
                }
            }
        }
    }
}

// MARK: - Processer

struct ProcessList: View {
    let monitor: Monitor
    @AppStorage("processSort") private var sortByMemory = false

    private var top: [ProcessEntry] {
        let sorted = sortByMemory
            ? monitor.processes.sorted { $0.memory > $1.memory }
            : monitor.processes.sorted { $0.cpu > $1.cpu }
        return Array(sorted.prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label("Mest aktiva processer", systemImage: "list.bullet")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $sortByMemory) {
                    Text("CPU").tag(false)
                    Text("Minne").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 110)
            }
            if top.isEmpty {
                Text("Läser processer…").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                ForEach(top) { p in
                    HStack(spacing: 6) {
                        AppIcon(pid: p.pid)
                        Text(p.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(sortByMemory ? Fmt.bytes(p.memory, memory: true)
                                          : p.cpu.formatted(.number.precision(.fractionLength(1))) + "%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .help("PID \(p.pid)")
                }
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 9).fill(.quaternary.opacity(0.6)))
    }
}

struct AppIcon: View {
    let pid: Int32

    var body: some View {
        if let icon = NSRunningApplication(processIdentifier: pid)?.icon {
            Image(nsImage: icon).resizable().frame(width: 14, height: 14)
        } else {
            Image(systemName: "gearshape.2")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .frame(width: 14, height: 14)
        }
    }
}
