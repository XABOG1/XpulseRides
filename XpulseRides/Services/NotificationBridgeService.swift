import Combine
import Foundation

/// Handles incoming notification bridge events (deep links `xpulserides://notify?...` and manual tests)
/// for WhatsApp and WhatsApp Business, forwarding "XN" frames to custom BLE receivers and showing
/// temporary banners on the HUD preview and Lock Screen Live Activity.
///
/// Note on iOS platform limits: iOS sandboxes third-party app notifications, so Xpulse Rides cannot
/// directly read incoming WhatsApp / WhatsApp Business notifications on device. For the stock
/// Hero Xpulse 200 dashboard, enable iOS ANCS in Settings -> Bluetooth -> [Device] -> Share System Notifications.
@MainActor
final class NotificationBridgeService: ObservableObject {
    @Published private(set) var activeAlert: DashboardNotificationAlert?
    @Published private(set) var recentAlerts: [DashboardNotificationAlert] = []

    var onAlertChanged: ((DashboardNotificationAlert?) -> Void)?
    private var dismissTask: Task<Void, Never>?

    /// Parses a deep link such as:
    /// `xpulserides://notify?app=whatsapp&from=Carlos&msg=Voy+en+camino`
    /// `xpulserides://notify?app=whatsapp_business&from=Cliente&msg=Confirmado`
    static func parseAlert(from url: URL) -> DashboardNotificationAlert? {
        guard url.scheme?.lowercased() == "xpulserides" else { return nil }
        let host = url.host?.lowercased() ?? ""
        let path = url.path.lowercased()
        guard host == "notify" || path == "/notify" else { return nil }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []

        func value(_ names: [String]) -> String? {
            for name in names {
                if let val = queryItems.first(where: { $0.name.lowercased() == name })?.value,
                   !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return val
                }
            }
            return nil
        }

        let appParam = (value(["app", "source", "bundle"]) ?? "whatsapp").lowercased()
        let app: DashboardNotificationApp
        switch appParam {
        case "whatsapp", "wa", "net.whatsapp.whatsapp":
            app = .whatsapp
        case "whatsapp_business", "whatsappbusiness", "wab", "w4b", "business", "net.whatsapp.whatsappsmb":
            app = .whatsappBusiness
        case "call", "llamada", "phone":
            app = .call
        default:
            app = .generic
        }

        let sender = value(["from", "sender", "title", "de"]) ?? app.displayName
        let message = value(["msg", "message", "body", "text", "texto"]) ?? "Nuevo mensaje"
        return DashboardNotificationAlert(app: app, sender: sender, message: message)
    }

    func emit(_ alert: DashboardNotificationAlert, autoDismissSeconds: UInt64 = 8) {
        dismissTask?.cancel()
        activeAlert = alert
        recentAlerts.insert(alert, at: 0)
        if recentAlerts.count > 10 {
            recentAlerts.removeLast(recentAlerts.count - 10)
        }
        onAlertChanged?(alert)

        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: autoDismissSeconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.clear()
        }
    }

    func clear() {
        dismissTask?.cancel()
        dismissTask = nil
        activeAlert = nil
        onAlertChanged?(nil)
    }
}
