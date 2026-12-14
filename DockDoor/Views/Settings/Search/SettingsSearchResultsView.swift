import SwiftUI

struct SettingsSearchResultsView: View {
    @ObservedObject var engine: SettingsSearchEngine
    let onSelect: (SettingsSearchItem) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if engine.results.isEmpty {
                    Text("No results")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                } else {
                    ForEach(engine.resultsByTab, id: \.tab) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.displayName)
                                .font(.headline)
                                .padding(.horizontal, 12)
                                .padding(.top, 12)
                            ForEach(group.items) { result in
                                SettingsSearchResultRow(item: result.item) {
                                    onSelect(result.item)
                                }
                            }
                        }
                        .padding(.bottom, 10)
                        .background(OrbitDockSurface(radius: 19))
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }
}

private struct SettingsSearchResultRow: View {
    let item: SettingsSearchItem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                OrbitDockModuleIcon(symbol: item.icon, size: 30)

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.callout)
                        .lineLimit(1)

                    if !item.section.isEmpty {
                        Text(item.section)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(OrbitDockSurface(radius: 10))
        }
        .buttonStyle(OrbitDockCardStyle(radius: 10))
        .padding(.horizontal, 4)
    }
}
