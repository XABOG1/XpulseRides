import Foundation

/// Metric formatting helpers tailored for Spanish-speaking motorcycle riders.
enum RideFormatters {
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_CO")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static func distance(meters: Double) -> String {
        guard meters.isFinite, meters >= 0 else { return "0 m" }
        if meters < 1000 {
            let rounded = Int((meters / 10).rounded() * 10)
            return "\(max(0, rounded)) m"
        }
        let km = meters / 1000.0
        if km < 100 {
            return String(format: "%.1f km", km)
        }
        return String(format: "%.0f km", km)
    }

    static func duration(seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0 min" }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return "\(hours) h \(minutes) min"
        }
        if minutes > 0 {
            return "\(minutes) min"
        }
        return "\(secs) s"
    }

    static func stopwatch(seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    static func speed(kmh: Double) -> String {
        guard kmh.isFinite, kmh >= 0 else { return "0 km/h" }
        return String(format: "%.0f km/h", kmh)
    }

    static func fuel(liters: Double) -> String {
        guard liters.isFinite, liters >= 0 else { return "0.00 L" }
        return String(format: "%.2f L", liters)
    }

    static func currency(amount: Double, symbol: String = "$") -> String {
        guard amount.isFinite, amount >= 0 else { return "\(symbol)0" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = amount >= 100 ? 0 : 2
        let formatted = formatter.string(from: NSNumber(value: amount)) ?? String(format: "%.0f", amount)
        return "\(symbol)\(formatted)"
    }

    static func dateTime(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }

    static func iso8601(_ date: Date) -> String {
        isoFormatter.string(from: date)
    }
}
