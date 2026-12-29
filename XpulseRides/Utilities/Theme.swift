import SwiftUI

/// Original dark-adventure design system for Xpulse Rides.
enum AppTheme {
    static let background = Color(red: 0.059, green: 0.090, blue: 0.165)     // #0F172A
    static let surface = Color(red: 0.118, green: 0.161, blue: 0.231)        // #1E293B
    static let surfaceElevated = Color(red: 0.165, green: 0.216, blue: 0.298)// #2A374C
    static let border = Color.white.opacity(0.08)

    static let accent = Color(red: 0.976, green: 0.451, blue: 0.086)         // #F97316
    static let accentSoft = accent.opacity(0.18)

    static let success = Color(red: 0.133, green: 0.773, blue: 0.369)        // #22C55E
    static let warning = Color(red: 0.961, green: 0.620, blue: 0.043)        // #F59E0B
    static let danger = Color(red: 0.937, green: 0.267, blue: 0.267)         // #EF4444
    static let info = Color(red: 0.220, green: 0.741, blue: 0.973)           // #38BDF8

    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.70)
    static let textTertiary = Color.white.opacity(0.45)

    static let cardCornerRadius: CGFloat = 16
    static let pillCornerRadius: CGFloat = 24
}

extension View {
    func rideCardStyle(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                    .fill(AppTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                            .stroke(AppTheme.border, lineWidth: 1)
                    )
            )
    }
}
