import SwiftUI

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let monitor: Monitor
    let done: () -> Void
    @State private var launchAtLogin = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("Visa i menyraden") {
                ForEach(Metric.allCases) { m in
                    Toggle(isOn: Binding(
                        get: { settings.shown.contains(m) },
                        set: { on in
                            if on { settings.shown.insert(m) } else { settings.shown.remove(m) }
                            monitor.renderMenuBar()
                        })) {
                        Label(m.title, systemImage: m.symbol)
                    }
                }
            }

            section("Stil") {
                Picker("", selection: $settings.style) {
                    ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: settings.style) { monitor.renderMenuBar() }
            }

            section("Uppdatering") {
                Picker("", selection: $settings.interval) {
                    Text("1 s").tag(1.0)
                    Text("2 s").tag(2.0)
                    Text("5 s").tag(5.0)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: settings.interval) { monitor.restartTimer() }
            }

            section("Varning") {
                Toggle("Rött i menyraden vid hög last", isOn: $settings.alertEnabled)
                    .onChange(of: settings.alertEnabled) { monitor.renderMenuBar() }
                Picker("", selection: $settings.alertThreshold) {
                    Text("70 %").tag(0.7)
                    Text("80 %").tag(0.8)
                    Text("90 %").tag(0.9)
                    Text("95 %").tag(0.95)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(!settings.alertEnabled)
                .onChange(of: settings.alertThreshold) { monitor.renderMenuBar() }
                Text("Gäller CPU, GPU och minne, snitt över de senaste mätningarna.")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            Toggle("Starta vid inloggning", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in
                    settings.launchAtLogin = on
                    launchAtLogin = settings.launchAtLogin
                }

            HStack {
                Spacer()
                Button("Klar", action: done).keyboardShortcut(.defaultAction)
            }
        }
        .toggleStyle(.checkbox)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9).fill(.quaternary.opacity(0.6)))
        .onAppear { launchAtLogin = settings.launchAtLogin }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}
