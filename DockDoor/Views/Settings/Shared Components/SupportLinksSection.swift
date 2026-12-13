import SwiftUI

struct SupportLinksSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SettingsLinkRow(
                title: "Versões do Orbit Dock",
                description: "Consulte as versões publicadas no GitHub",
                icon: "arrow.down.circle",
                iconColor: .purple,
                destination: Links.orbitReleases
            )
            Divider().padding(.leading, 40)

            SettingsLinkRow(
                title: "Report a Bug",
                description: "Help us improve by reporting issues",
                icon: "ladybug.fill",
                iconColor: .red,
                destination: Links.bugReport
            )

            Divider().padding(.leading, 40)

            SettingsLinkRow(
                title: "Request a Feature",
                description: "Sugira melhorias para o Orbit Dock",
                icon: "lightbulb.fill",
                iconColor: .yellow,
                destination: Links.featureRequest
            )

            Divider().padding(.leading, 40)

            SettingsLinkRow(
                title: "Contribute Translation",
                description: "Help make DockDoor available in your language",
                icon: "globe",
                iconColor: .blue,
                destination: Links.translations
            )

            Divider().padding(.leading, 40)

            SettingsLinkRow(
                title: "View Source Code",
                description: "Código aberto do Orbit Dock no GitHub",
                icon: "chevron.left.forwardslash.chevron.right",
                iconColor: .purple,
                destination: Links.repository
            )
        }
    }
}
