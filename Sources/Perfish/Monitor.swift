import SwiftUI
import AppKit
import ServiceManagement

enum Metric: String, CaseIterable, Identifiable {
    case cpu, gpu, memory, network, disk
    var id: Self { self }
    var title: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "Minne"
        case .network: "Nätverk"
        case .disk: "Disk"
        }
    }
    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "square.stack.3d.up"
        case .memory: "memorychip"
        case .network: "network"
        case .disk: "internaldrive"
        }
    }
    var tint: Color {
        switch self {
        case .cpu: .blue
        case .gpu: .purple
        case .memory: .green
        case .network: .orange
        case .disk: .pink
        }
    }
}

enum MenuBarStyle: String, CaseIterable, Identifiable {
    case graphs, text
    var id: Self { self }
    var title: String { self == .graphs ? "Grafer" : "Text" }
}

@Observable
final class AppSettings {
    private let d = UserDefaults.standard

    var shown: Set<Metric> {
        didSet { d.set(shown.map(\.rawValue), forKey: "shown") }
    }
    var style: MenuBarStyle {
        didSet { d.set(style.rawValue, forKey: "style") }
    }
    var interval: Double {
        didSet { d.set(interval, forKey: "interval") }
    }
    /// Färga CPU/GPU/minne rött i menyraden över gränsen.
    var alertEnabled: Bool {
        didSet { d.set(alertEnabled, forKey: "alertEnabled") }
    }
    var alertThreshold: Double {
        didSet { d.set(alertThreshold, forKey: "alertThreshold") }
    }

    init() {
        if let raw = d.stringArray(forKey: "shown") {
            shown = Set(raw.compactMap(Metric.init(rawValue:)))
        } else {
            shown = [.cpu, .gpu, .memory, .network]
        }
        style = MenuBarStyle(rawValue: d.string(forKey: "style") ?? "") ?? .graphs
        let i = d.double(forKey: "interval")
        interval = i > 0 ? i : 1
        alertEnabled = d.object(forKey: "alertEnabled") as? Bool ?? true
        let t = d.double(forKey: "alertThreshold")
        alertThreshold = t > 0 ? t : 0.9
    }

    var orderedShown: [Metric] { Metric.allCases.filter(shown.contains) }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Perfish: kunde inte ändra autostart: \(error)")
            }
        }
    }
}

struct Rate { var a: Double = 0; var b: Double = 0 } // byte/s (in/ut eller läs/skriv)

@MainActor
@Observable
final class Monitor {
    static let historyLength = 60

    let settings: AppSettings

    private(set) var cpu = CPUSample()
    private(set) var cpuHistory: [Double] = []
    private(set) var cpuSystemHistory: [Double] = []
    private(set) var loadAverage: [Double] = []

    private(set) var gpu = GPUSample()
    private(set) var gpuHistory: [Double] = []

    private(set) var memory = MemorySample()
    private(set) var memoryHistory: [Double] = []

    private(set) var net = Rate()
    private(set) var netInHistory: [Double] = []
    private(set) var netOutHistory: [Double] = []
    private(set) var netTotal = Rate()
    private(set) var primaryInterface: (name: String, ip: String?)?

    private(set) var disk = Rate()
    private(set) var diskReadHistory: [Double] = []
    private(set) var diskWriteHistory: [Double] = []
    private(set) var diskSpace: (free: Int64, total: Int64)?

    private(set) var processes: [ProcessEntry] = []

    private(set) var menuBarImage: NSImage = Monitor.placeholderImage

    let cpuBrand = SystemInfo.cpuBrand()
    let coreCounts = SystemInfo.coreCounts()
    let gpuInfo = GPUSampler.info()

    @ObservationIgnored private let cpuSampler = CPUSampler()
    @ObservationIgnored private var lastNet: NetworkCounters?
    @ObservationIgnored private var lastDisk: DiskCounters?
    @ObservationIgnored private var lastTime: Date?
    @ObservationIgnored private var startNet: NetworkCounters?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var tickCount = 0
    @ObservationIgnored private var dropdownVisible = false
    @ObservationIgnored private var processFetchRunning = false

    init(settings: AppSettings) {
        self.settings = settings
        tick()
        restartTimer()
    }

    func restartTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: settings.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = settings.interval * 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func setDropdownVisible(_ visible: Bool) {
        dropdownVisible = visible
        if visible { refreshProcesses() }
    }

    private func push(_ value: Double, to array: inout [Double]) {
        array.append(value)
        if array.count > Self.historyLength { array.removeFirst(array.count - Self.historyLength) }
    }

    func tick() {
        let now = Date()
        let dt = lastTime.map { now.timeIntervalSince($0) } ?? 0
        lastTime = now

        if let c = cpuSampler.sample() {
            cpu = c
            push(c.total, to: &cpuHistory)
            push(c.system, to: &cpuSystemHistory)
        }
        loadAverage = CPUSampler.loadAverage()

        gpu = GPUSampler.sample()
        push(gpu.utilization, to: &gpuHistory)

        memory = MemorySampler.sample()
        push(memory.fraction, to: &memoryHistory)

        let n = NetworkSampler.counters()
        if startNet == nil { startNet = n }
        if let last = lastNet, dt > 0 {
            net = Rate(a: Double(n.bytesIn &- last.bytesIn) / dt, b: Double(n.bytesOut &- last.bytesOut) / dt)
            push(net.a, to: &netInHistory)
            push(net.b, to: &netOutHistory)
        }
        lastNet = n
        if let s = startNet {
            netTotal = Rate(a: Double(n.bytesIn &- s.bytesIn), b: Double(n.bytesOut &- s.bytesOut))
        }

        let dc = DiskSampler.counters()
        if let last = lastDisk, dt > 0 {
            disk = Rate(a: Double(dc.read &- last.read) / dt, b: Double(dc.written &- last.written) / dt)
            push(disk.a, to: &diskReadHistory)
            push(disk.b, to: &diskWriteHistory)
        }
        lastDisk = dc

        // Mer sällan: diskutrymme och nätverksgränssnitt
        if tickCount % 10 == 0 {
            diskSpace = DiskSampler.space()
            primaryInterface = NetworkSampler.primaryInterface()
        }
        if dropdownVisible, tickCount % max(1, Int((2 / settings.interval).rounded())) == 0 {
            refreshProcesses()
        }
        tickCount += 1

        renderMenuBar()
    }

    func refreshProcesses() {
        guard !processFetchRunning else { return }
        processFetchRunning = true
        Task.detached(priority: .utility) {
            let list = ProcessSampler.sample()
            await MainActor.run {
                self.processes = list
                self.processFetchRunning = false
            }
        }
    }

    // MARK: Menyrad

    /// Mått som ligger över varningsgränsen (snitt av de senaste 3 mätningarna, så att korta toppar inte blinkar).
    var alerts: Set<Metric> {
        guard settings.alertEnabled else { return [] }
        func avg(_ h: [Double]) -> Double {
            let tail = h.suffix(3)
            return tail.isEmpty ? 0 : tail.reduce(0, +) / Double(tail.count)
        }
        var result: Set<Metric> = []
        if avg(cpuHistory) >= settings.alertThreshold { result.insert(.cpu) }
        if avg(gpuHistory) >= settings.alertThreshold { result.insert(.gpu) }
        if avg(memoryHistory) >= settings.alertThreshold { result.insert(.memory) }
        return result
    }

    func renderMenuBar() {
        let metrics = settings.orderedShown
        guard !metrics.isEmpty else {
            menuBarImage = Self.placeholderImage
            return
        }
        let alerts = alerts.intersection(metrics)
        // Utan larm: mallbild som systemet färgar. Med larm: färgbild, grundfärg efter menyradens utseende.
        let base: Color = alerts.isEmpty ? .black : (menuBarIsDark() ? .white : .black)
        let view = MenuBarLabel(monitor: self, metrics: metrics, style: settings.style, base: base, alerts: alerts)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        if let img = renderer.nsImage {
            img.isTemplate = alerts.isEmpty
            menuBarImage = img
        }
    }

    /// Menyradens utseende kan skilja sig från appens (t.ex. ljus bakgrundsbild i mörkt läge),
    /// så läs det från statusradsfönstret om det går.
    private func menuBarIsDark() -> Bool {
        // Första mätningen görs i PerfishApp.init(), innan NSApplication finns: då är NSApp nil.
        guard let app = NSApp else {
            return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        }
        let statusWindow = app.windows.first { String(describing: type(of: $0)).contains("StatusBar") }
        let appearance = statusWindow?.contentView?.effectiveAppearance ?? app.effectiveAppearance
        return appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private static let placeholderImage: NSImage = {
        let img = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: "Perfish")
            ?? NSImage()
        img.isTemplate = true
        return img
    }()
}
