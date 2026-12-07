import Foundation

enum Fmt {
    static func percent(_ v: Double) -> String {
        "\(Int((v * 100).rounded()))%"
    }

    private static func formatter(_ style: ByteCountFormatter.CountStyle) -> ByteCountFormatter {
        let f = ByteCountFormatter()
        f.countStyle = style
        f.allowsNonnumericFormatting = false
        if style == .file { f.allowedUnits = [.useKB, .useMB, .useGB, .useTB] }
        return f
    }
    private static let fileFormatter = formatter(.file)
    private static let memoryFormatter = formatter(.memory)

    static func bytes(_ v: Double, memory: Bool = false) -> String {
        (memory ? memoryFormatter : fileFormatter).string(fromByteCount: Int64(max(0, v)))
    }

    static func bytes(_ v: UInt64, memory: Bool = false) -> String {
        bytes(Double(v), memory: memory)
    }

    static func rate(_ v: Double) -> String {
        bytes(v) + "/s"
    }

    /// Kort format för menyraden: "980K", "1,2M", "34M".
    static func compactRate(_ v: Double) -> String {
        let units = ["B", "K", "M", "G"]
        var value = max(0, v)
        var i = 0
        while value >= 1000, i < units.count - 1 {
            value /= 1000
            i += 1
        }
        if i == 0 { return "0K" }
        let digits = value < 10 ? 1 : 0
        return value.formatted(.number.precision(.fractionLength(digits))) + units[i]
    }

    static func uptime() -> String {
        let s = Int(ProcessInfo.processInfo.systemUptime)
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d) d \(h) h" }
        if h > 0 { return "\(h) h \(m) min" }
        return "\(m) min"
    }
}
