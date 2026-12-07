import SwiftUI
import AppKit

/// Felsökning: `Perfish --snapshot <mapp>` renderar menyraden och dropdownen till PNG och avslutar.
@MainActor
enum Snapshot {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let settings = AppSettings()
        let previous = settings.shown
        settings.shown = Set(Metric.allCases)
        let monitor = Monitor(settings: settings)
        monitor.setDropdownVisible(true)
        for _ in 0..<8 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            monitor.tick()
        }

        for style in MenuBarStyle.allCases {
            let label = MenuBarLabel(monitor: monitor, metrics: settings.orderedShown, style: style)
                .padding(4)
                .background(Color(white: 0.92))
            save(label, to: dir.appendingPathComponent("menubar-\(style.rawValue).png"))
            for dark in [false, true] {
                let alert = MenuBarLabel(monitor: monitor, metrics: settings.orderedShown, style: style,
                                         base: dark ? .white : .black, alerts: [.cpu, .memory])
                    .padding(4)
                    .background(dark ? Color(white: 0.15) : Color(white: 0.92))
                save(alert, to: dir.appendingPathComponent("menubar-\(style.rawValue)-alert-\(dark ? "dark" : "light").png"))
            }
        }
        for scheme in [ColorScheme.light, .dark] {
            let view = DropdownView(monitor: monitor, settings: settings)
                .background(scheme == .dark ? Color(white: 0.18) : Color(white: 0.96))
                .environment(\.colorScheme, scheme)
            save(view, to: dir.appendingPathComponent("dropdown-\(scheme == .dark ? "dark" : "light").png"))
        }
        settings.shown = previous
        exit(0)
    }

    private static func save<V: View>(_ view: V, to url: URL) {
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let cg = r.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
