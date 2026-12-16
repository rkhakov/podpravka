import SwiftUI

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "appearance"

    var id: Self { self }

    var title: String {
        switch self {
        case .system: String(localized: "Как в системе")
        case .light: String(localized: "Светлая")
        case .dark: String(localized: "Тёмная")
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    /// Applies to every window; nil follows the system setting.
    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

struct SettingsView: View {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Тема оформления").font(.headline)
            HStack(spacing: 16) {
                ForEach(Appearance.allCases) { option in
                    AppearanceCard(option: option, isSelected: appearance == option) {
                        withAnimation(.snappy) { appearance = option }
                    }
                }
            }
            Text("«Как в системе» переключается вместе с macOS.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .fixedSize()
        .onChange(of: appearance) { _, value in value.apply() }
    }
}

/// A miniature window in the given theme, like the one in System Settings.
struct AppearanceCard: View {
    let option: Appearance
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                preview
                    .frame(width: 104, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: isSelected ? 3 : 1)
                    )
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                Label(option.title, systemImage: option.symbol)
                    .font(.callout)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var preview: some View {
        switch option {
        case .light: MiniWindow(dark: false)
        case .dark: MiniWindow(dark: true)
        case .system:
            ZStack {
                MiniWindow(dark: false)
                MiniWindow(dark: true).mask(HStack(spacing: 0) { Color.clear; Color.black })
            }
        }
    }
}

private struct MiniWindow: View {
    let dark: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: dark ? [Color(white: 0.16), Color(white: 0.1)] : [Color(white: 0.95), Color(white: 0.86)],
                startPoint: .top, endPoint: .bottom
            )
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.white)
                .frame(width: 50, height: 32)
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                .offset(x: 30, y: 22)
            Capsule()
                .fill(dark ? Color(white: 0.3) : .white)
                .frame(width: 8, height: 34)
                .offset(x: 10, y: 20)
            HStack(spacing: 3) {
                Circle().fill(.red)
                Circle().fill(.yellow)
                Circle().fill(.green)
            }
            .frame(width: 20, height: 5)
            .offset(x: 7, y: 7)
        }
    }
}
