import ActivityKit
import SwiftUI
import WidgetKit

struct NavigationLiveActivityWidget: Widget {
    private static let accent = Color(red: 0.784, green: 0.635, blue: 0.353)      // Champagne Gold
    private static let warning = Color(red: 0.902, green: 0.710, blue: 0.400)     // Warm Amber
    private static let background = Color(red: 0.043, green: 0.055, blue: 0.078)  // Obsidian

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NavigationActivityAttributes.self) { context in
            lockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Self.background)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let tint = context.state.isOffRoute || context.state.isRerouting ? Self.warning : Self.accent
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(tint)
                            .frame(width: 44, height: 44)
                        Image(systemName: context.state.maneuverSystemImage)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(context.state.speedText)
                            .font(.headline.weight(.black).monospacedDigit())
                            .foregroundStyle(tint)
                        Text(context.state.etaText)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(context.state.distanceToTurnText)
                                .font(.title3.weight(.heavy).monospacedDigit())
                                .foregroundStyle(.white)
                            Text(context.state.instructionText)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(2)
                        }
                        if let alertTitle = context.state.alertBadgeTitle,
                           let alertMsg = context.state.alertBadgeMessage {
                            HStack(spacing: 6) {
                                Image(systemName: "message.badge.filled.fill")
                                    .foregroundStyle(.green)
                                Text("\(alertTitle): \(alertMsg)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                            }
                        } else if let preview = context.state.nextTurnPreview {
                            Text("Luego: \(preview)")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.65))
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                Image(systemName: context.state.maneuverSystemImage)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tint)
            } compactTrailing: {
                Text(context.state.distanceToTurnText)
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
            } minimal: {
                Image(systemName: context.state.maneuverSystemImage)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(tint)
            }
        }
    }

    @ViewBuilder
    private func lockScreenView(
        attributes: NavigationActivityAttributes,
        state: NavigationActivityAttributes.ContentState
    ) -> some View {
        let tint = state.isOffRoute || state.isRerouting ? Self.warning : Self.accent

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(tint)
                        .frame(width: 54, height: 54)
                    Image(systemName: state.maneuverSystemImage)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(state.isRerouting ? "Recalculando..." : state.distanceToTurnText)
                            .font(.title2.weight(.heavy).monospacedDigit())
                            .foregroundStyle(.white)
                        if state.isOffRoute && !state.isRerouting {
                            Text("Fuera de ruta")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Self.background)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Self.warning))
                        }
                    }
                    Text(state.instructionText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(2)
                    if let preview = state.nextTurnPreview, !state.isOffRoute {
                        Text("Luego: \(preview)")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(state.speedText)
                        .font(.headline.weight(.black).monospacedDigit())
                        .foregroundStyle(tint)
                    Text(state.etaText)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                    Text(state.remainingDistanceText)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.6))
                }
            }

            if let alertTitle = state.alertBadgeTitle, let alertMsg = state.alertBadgeMessage {
                HStack(spacing: 8) {
                    Image(systemName: "message.badge.filled.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                    Text(alertTitle)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                    Text(alertMsg)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.green.opacity(0.18))
                )
            }
        }
        .padding(14)
    }
}
