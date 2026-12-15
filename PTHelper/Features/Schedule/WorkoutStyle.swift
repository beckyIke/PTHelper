import SwiftUI

/// Surfaces from the routine-player proposal, with matching dark appearances.
enum WorkoutStyle {
    static let background = adaptive(0xF8FBFC, 0x101B22)
    static let ink = adaptive(0x182D3C, 0xE4EDF2)
    static let muted = adaptive(0x60717C, 0xAABBC6)
    static let line = adaptive(0xDAE4E7, 0x31444E)
    static let soft = adaptive(0xEAF1F5, 0x203440)
    static let restTop = adaptive(0xF7FBF9, 0x111E1A)
    static let restBottom = adaptive(0xEAF4ED, 0x192E24)
    static let restLine = adaptive(0xB7D4C1, 0x3C6650)
    static let card = adaptive(0xFFFFFF, 0x1B2A33)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

struct WorkoutSheetHeader: View {
    @Environment(\.dismiss) private var dismiss
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Text(title).font(.title2.weight(.bold)).tracking(-0.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(WorkoutStyle.soft, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Close sheet")
            }
            Label("Routine paused · Your place is saved", systemImage: "pause")
                .font(.caption).foregroundStyle(WorkoutStyle.muted)
        }
    }
}

struct WorkoutPill: View {
    let text: String
    var tint: Color = .ptAccent

    var body: some View {
        Text(text).font(.caption.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(tint).padding(.horizontal, 12).padding(.vertical, 8)
            .background(tint.opacity(0.08), in: Capsule())
    }
}
