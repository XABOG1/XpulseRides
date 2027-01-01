import ActivityKit
import Foundation

/// Shared Live Activity model compiled into both the main app and the XpulseRidesWidgets extension.
public struct NavigationActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var maneuverSystemImage: String
        public var maneuverLabel: String
        public var distanceToTurnText: String
        public var instructionText: String
        public var nextTurnPreview: String?
        public var remainingDistanceText: String
        public var etaText: String
        public var speedText: String
        public var isOffRoute: Bool
        public var isRerouting: Bool
        public var alertBadgeTitle: String?
        public var alertBadgeMessage: String?

        public init(
            maneuverSystemImage: String,
            maneuverLabel: String,
            distanceToTurnText: String,
            instructionText: String,
            nextTurnPreview: String? = nil,
            remainingDistanceText: String,
            etaText: String,
            speedText: String,
            isOffRoute: Bool = false,
            isRerouting: Bool = false,
            alertBadgeTitle: String? = nil,
            alertBadgeMessage: String? = nil
        ) {
            self.maneuverSystemImage = maneuverSystemImage
            self.maneuverLabel = maneuverLabel
            self.distanceToTurnText = distanceToTurnText
            self.instructionText = instructionText
            self.nextTurnPreview = nextTurnPreview
            self.remainingDistanceText = remainingDistanceText
            self.etaText = etaText
            self.speedText = speedText
            self.isOffRoute = isOffRoute
            self.isRerouting = isRerouting
            self.alertBadgeTitle = alertBadgeTitle
            self.alertBadgeMessage = alertBadgeMessage
        }
    }

    public var routeName: String

    public init(routeName: String) {
        self.routeName = routeName
    }
}
