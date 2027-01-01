import ActivityKit
import Foundation
import UserNotifications

/// Manages lock-screen navigation guidance via both ActivityKit Live Activities (Dynamic Island + Lock Screen)
/// and a single-replacing silent local notification fallback when Live Activities are unavailable.
@MainActor
final class LockScreenNavigationService {
    private static let notificationIdentifier = "xpulserides.active_navigation"

    private var activity: Activity<NavigationActivityAttributes>?
    private var lastActivityUpdateAt: Date = .distantPast
    private var lastNotificationKey: String?
    private var isActive = false

    func requestNotificationPermissionIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
    }

    func start(routeName: String, initialState: NavigationActivityAttributes.ContentState, enabled: Bool) {
        guard enabled else {
            stop()
            return
        }

        isActive = true
        lastNotificationKey = nil
        lastActivityUpdateAt = Date()
        requestNotificationPermissionIfNeeded()

        if ActivityAuthorizationInfo().areActivitiesEnabled {
            // Clean up any stale activity from a previous session.
            if let existing = activity {
                Task {
                    await existing.end(nil, dismissalPolicy: .immediate)
                }
                activity = nil
            }
            for stale in Activity<NavigationActivityAttributes>.activities {
                Task {
                    await stale.end(nil, dismissalPolicy: .immediate)
                }
            }

            let attributes = NavigationActivityAttributes(routeName: routeName)
            let content = ActivityContent(state: initialState, staleDate: nil)
            do {
                activity = try Activity.request(
                    attributes: attributes,
                    content: content,
                    pushType: nil
                )
            } catch {
                print("[LiveActivity] Could not start: \(error.localizedDescription)")
            }
        }

        postFallbackNotificationIfNeeded(state: initialState, force: true)
    }

    func update(state: NavigationActivityAttributes.ContentState, enabled: Bool, force: Bool = false) {
        guard enabled else {
            stop()
            return
        }
        guard isActive else { return }

        let now = Date()
        if let activity {
            if force || now.timeIntervalSince(lastActivityUpdateAt) >= 1.5 {
                lastActivityUpdateAt = now
                let content = ActivityContent(state: state, staleDate: nil)
                Task {
                    await activity.update(content)
                }
            }
        }

        // Only update the fallback notification when Live Activities are disabled or couldn't start,
        // so users don't see duplicate lock-screen cards.
        if activity == nil {
            postFallbackNotificationIfNeeded(state: state, force: force)
        }
    }

    func stop() {
        isActive = false
        lastNotificationKey = nil

        if let current = activity {
            activity = nil
            Task {
                await current.end(nil, dismissalPolicy: .immediate)
            }
        }

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationIdentifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.notificationIdentifier])
    }

    private func postFallbackNotificationIfNeeded(state: NavigationActivityAttributes.ContentState, force: Bool) {
        let key = "\(state.maneuverLabel)|\(state.instructionText)|\(state.distanceToTurnText)|\(state.isOffRoute)|\(state.isRerouting)|\(state.alertBadgeTitle ?? "")"
        guard force || key != lastNotificationKey else { return }
        lastNotificationKey = key

        let content = UNMutableNotificationContent()
        if state.isRerouting {
            content.title = "Recalculando ruta..."
        } else if state.isOffRoute {
            content.title = "Fuera de ruta · \(state.distanceToTurnText)"
        } else {
            content.title = "\(state.maneuverLabel) · \(state.distanceToTurnText)"
        }

        var bodyLines: [String] = [state.instructionText]
        if let preview = state.nextTurnPreview, !state.isOffRoute {
            bodyLines.append("Luego: \(preview)")
        }
        bodyLines.append("\(state.remainingDistanceText) · \(state.etaText) · \(state.speedText)")
        if let alertTitle = state.alertBadgeTitle, let alertMsg = state.alertBadgeMessage {
            bodyLines.append("\(alertTitle): \(alertMsg)")
        }
        content.body = bodyLines.joined(separator: "\n")
        content.interruptionLevel = .timeSensitive
        content.sound = nil

        let request = UNNotificationRequest(
            identifier: Self.notificationIdentifier,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                print("[LockScreenNotification] Error posting update: \(error.localizedDescription)")
            }
        }
    }
}
