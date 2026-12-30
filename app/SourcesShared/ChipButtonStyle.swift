import SwiftUI

extension View {
    /// Let the system handle highlighting, focus, accessibility and pressed states.
    @ViewBuilder func primaryActionButton(size: ControlSize = .large, tint: Color = Theme.Palette.accent, ink: Color = Theme.Palette.onAccent) -> some View {
        let action = self.font(Theme.Typography.label.bold()).controlSize(size)
            .buttonBorderShape(.capsule).tint(tint).foregroundStyle(ink)
        if #available(iOS 26, macOS 26, tvOS 26, *) {
            action.buttonStyle(.glassProminent)
        } else {
            action.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder func actionChip(selected: Bool = false, destructive: Bool = false) -> some View {
        let chip = self.font(Theme.Typography.label)
            .foregroundStyle(selected ? Theme.Palette.onAccent : Color.primary)
            .buttonBorderShape(.capsule)
            .accessibilityAddTraits(selected ? .isSelected : [])
            #if !os(tvOS)
            .controlSize(.large)
            #endif
        let tint = destructive ? Theme.Palette.danger : selected ? Theme.Palette.accent : nil
        if #available(iOS 26, macOS 26, tvOS 26, *) {
            chip.buttonStyle(.glass(.regular.tint(tint)))
        } else {
            if selected || destructive {
                chip.buttonStyle(.borderedProminent).tint(tint)
            } else {
                chip.buttonStyle(.bordered)
            }
        }
    }

    /// Preserve exact dimensions for playback controls, menu labels and the floating tab bar.
    @ViewBuilder func controlGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = true) -> some View {
        if #available(iOS 26, macOS 26, tvOS 26, *) {
            glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background(tint ?? .clear, in: shape).background(.regularMaterial, in: shape)
        }
    }
}
