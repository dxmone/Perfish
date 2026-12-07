import SwiftUI

@main
struct PerfishApp: App {
    @State private var settings: AppSettings
    @State private var monitor: Monitor

    init() {
        Snapshot.runIfRequested()
        let s = AppSettings()
        _settings = State(initialValue: s)
        _monitor = State(initialValue: Monitor(settings: s))
    }

    var body: some Scene {
        MenuBarExtra {
            DropdownView(monitor: monitor, settings: settings)
        } label: {
            Image(nsImage: monitor.menuBarImage)
        }
        .menuBarExtraStyle(.window)
    }
}
