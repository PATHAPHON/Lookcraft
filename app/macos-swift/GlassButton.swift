import SwiftUI

enum GlassButtonVariant {
    case primary
    case secondary
}

enum GlassButtonSize {
    case regular
    case compact

    var fontSize: CGFloat {
        switch self {
        case .regular: return 13.5
        case .compact: return 13
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .regular: return 18
        case .compact: return 14
        }
    }

    var verticalPadding: CGFloat {
        switch self {
        case .regular: return 9
        case .compact: return 8
        }
    }
}

/// Shared Liquid Glass capsule button modeled after Screen Break's frosted pill controls.
struct GlassButton: View {
    let title: String
    var icon: AnyView? = nil
    var systemImage: String? = nil
    var variant: GlassButtonVariant = .secondary
    var size: GlassButtonSize = .regular
    var enabled: Bool = true
    var staticSnapshot: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    icon
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: size.fontSize - 1, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: size.fontSize, weight: .semibold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(.white.opacity(foregroundOpacity))
            .padding(.horizontal, size.horizontalPadding)
            .padding(.vertical, size.verticalPadding)
            .modifier(
                GlassButtonSurfaceModifier(
                    variant: variant,
                    enabled: enabled,
                    isHovered: isHovered,
                    staticSnapshot: staticSnapshot
                )
            )
            .scaleEffect(isHovered && enabled ? 1.03 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var foregroundOpacity: Double {
        guard enabled else { return 0.45 }
        return variant == .primary ? 0.98 : 0.96
    }
}

private struct GlassButtonSurfaceModifier: ViewModifier {
    let variant: GlassButtonVariant
    let enabled: Bool
    let isHovered: Bool
    let staticSnapshot: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !staticSnapshot {
            content
                .background(
                    Capsule()
                        .fill(.white.opacity(liquidTintOpacity))
                )
                .glassEffect(enabled ? .regular.interactive() : .regular, in: .capsule)
        } else {
            content
                .background(
                    Capsule()
                        .fill(.white.opacity(fallbackFillOpacity))
                        .overlay(
                            Capsule()
                                .strokeBorder(.white.opacity(fallbackStrokeOpacity), lineWidth: 1)
                        )
                )
        }
    }

    private var liquidTintOpacity: Double {
        guard enabled else { return 0.04 }
        switch variant {
        case .primary:
            return isHovered ? 0.24 : 0.16
        case .secondary:
            return isHovered ? 0.16 : 0.08
        }
    }

    private var fallbackFillOpacity: Double {
        guard enabled else { return 0.08 }
        switch variant {
        case .primary:
            return isHovered ? 0.34 : 0.24
        case .secondary:
            return isHovered ? 0.28 : 0.18
        }
    }

    private var fallbackStrokeOpacity: Double {
        guard enabled else { return 0.12 }
        return variant == .primary ? 0.36 : 0.28
    }
}

/// Storybook-style catalog showcasing all GlassButton variants, sizes, and states.
struct GlassButtonStorybookView: View {
    var staticSnapshot: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("GlassButton Storybook")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))

            HStack(spacing: 10) {
                GlassButton(title: "Primary", variant: .primary, staticSnapshot: staticSnapshot) {}
                GlassButton(title: "Secondary", variant: .secondary, staticSnapshot: staticSnapshot) {}
                GlassButton(title: "With Icon", systemImage: "lock", variant: .secondary, staticSnapshot: staticSnapshot) {}
                GlassButton(title: "Disabled", variant: .secondary, enabled: false, staticSnapshot: staticSnapshot) {}
            }

            HStack(spacing: 8) {
                GlassButton(title: "Start this break now", variant: .primary, size: .compact, staticSnapshot: staticSnapshot) {}
                GlassButton(title: "+1m", variant: .secondary, size: .compact, staticSnapshot: staticSnapshot) {}
                GlassButton(title: "+5m", variant: .secondary, size: .compact, staticSnapshot: staticSnapshot) {}
                GlassButton(title: "+15m", variant: .secondary, size: .compact, staticSnapshot: staticSnapshot) {}
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.10, green: 0.12, blue: 0.18))
        )
    }
}
