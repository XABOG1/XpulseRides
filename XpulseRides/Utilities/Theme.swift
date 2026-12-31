import SwiftUI

/// Refined Obsidian & Champagne Gold design system for Xpulse Rides.
enum AppTheme {
    static let background = Color(red: 0.043, green: 0.055, blue: 0.078)      // #0B0E14
    static let surface = Color(red: 0.078, green: 0.098, blue: 0.133)         // #141922
    static let surfaceElevated = Color(red: 0.118, green: 0.149, blue: 0.200) // #1E2633
    static let border = Color.white.opacity(0.09)

    static let accent = Color(red: 0.784, green: 0.635, blue: 0.353)          // #C8A25A (Champagne Gold)
    static let accentSoft = accent.opacity(0.16)
    static let onAccent = Color(red: 0.043, green: 0.055, blue: 0.078)        // #0B0E14 (High-contrast ink on gold)
    static let routeStroke = Color(red: 0.831, green: 0.608, blue: 0.294)     // #D49B4B (Rich gold w/ dark casing)

    static let success = Color(red: 0.204, green: 0.780, blue: 0.541)         // #34C78A (Sage Emerald)
    static let warning = Color(red: 0.902, green: 0.710, blue: 0.400)         // #E6B566 (Warm Amber)
    static let danger = Color(red: 0.851, green: 0.420, blue: 0.420)          // #D96B6B (Muted Rose-Crimson)
    static let info = Color(red: 0.435, green: 0.659, blue: 0.863)            // #6FA8DC (Steel Sky Blue)

    static let textPrimary = Color(red: 0.961, green: 0.965, blue: 0.973)     // #F5F6F8
    static let textSecondary = Color(red: 0.720, green: 0.750, blue: 0.800)   // #B8BFCC
    static let textTertiary = Color(red: 0.480, green: 0.520, blue: 0.590)    // #7A8596

    static let cardCornerRadius: CGFloat = 16
    static let pillCornerRadius: CGFloat = 24
}

extension View {
    func rideCardStyle(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                    .fill(AppTheme.surface.opacity(0.96))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                            .stroke(AppTheme.border, lineWidth: 1)
                    )
            )
    }
}
