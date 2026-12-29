import SwiftUI

/// Add-ons installed on your account, read live from the engine. You can remove a non-default addon
/// here; install new ones from the Stremio web or mobile app (they sync down on next launch).
struct AddonsView: View {
    @EnvironmentObject private var account: StremioAccount
    @EnvironmentObject private var core: CoreBridge
    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                Text("Add-ons").screenTitleStyle()
                if !account.isSignedIn {
                    hint("Sign in to manage your add-ons. They sync from the Stremio web or mobile app.")
                } else if core.addons.isEmpty {
                    hint("No add-ons found on your account yet. Install them from the Stremio web or mobile app and they will sync down on next launch.")
                } else {
                    ForEach(core.addons) { addon in addonRow(addon) }
                }
            }
            .padding(.horizontal, Theme.Space.screenInset)
            .padding(.vertical, Theme.Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.Palette.canvas.ignoresSafeArea())
    }

    private func addonRow(_ addon: CoreDescriptor) -> some View {
        #if os(tvOS)
        let row = AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Space.md))
        #else
        let row = AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.sm))
        #endif
        return row {
            HStack(alignment: .top, spacing: Theme.Space.sm) {
                Image(systemName: addon.providesStreams ? "play.rectangle.on.rectangle.fill" : "puzzlepiece.extension.fill")
                    .font(.title2)
                    .foregroundStyle(addon.providesStreams ? Theme.Palette.accent : Theme.Palette.textTertiary)
                    .frame(minWidth: 28)
                VStack(alignment: .leading, spacing: 8) {
                    Text(addon.manifest.name).font(Theme.Typography.cardTitle).foregroundStyle(Theme.Palette.textPrimary)
                    Text(addon.capabilities).font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)
                    Text(addon.host).font(.caption.monospaced()).foregroundStyle(Theme.Palette.textTertiary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !addon.isProtected {
                Button { core.uninstallAddon(addon) } label: { Label("Remove", systemImage: "trash") }
                    .actionChip(destructive: true)
                    .fixedSize()   // keep the Remove chip at its intrinsic width so a narrow phone row can't squeeze the label to one glyph per line
            }
        }
        .padding(Theme.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Palette.surface1, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.Palette.textSecondary)
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.top, Theme.Space.sm)
    }
}
