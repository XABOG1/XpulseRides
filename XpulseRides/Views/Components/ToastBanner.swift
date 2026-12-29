import SwiftUI

struct ToastBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(AppTheme.accent)
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            Capsule(style: .continuous)
                .fill(AppTheme.surfaceElevated)
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(AppTheme.accent.opacity(0.4), lineWidth: 1)
                )
        )
    }
}
