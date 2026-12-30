#if os(iOS)
import SwiftUI
import SkinKitWidgets
import PVThemes

enum LibraryScope: String, CaseIterable, Identifiable {
    case local, remote, combined

    var id: Self { self }

    var title: String {
        switch self {
        case .local: String(localized: "Local")
        case .remote: String(localized: "Remote")
        case .combined: String(localized: "Combined")
        }
    }

    var symbol: String {
        switch self {
        case .local: "internaldrive"
        case .remote: "server.rack"
        case .combined: "square.stack.3d.up"
        }
    }

    /// A nil result defers the selection until a server is saved.
    func selection(server: String?) -> (serverID: String, combinedServer: String)? {
        if self == .local { return ("", "") }
        guard let server, !server.isEmpty else { return nil }
        return (server, self == .combined ? server : "")
    }

    static func current(server: String, combinedServer: String) -> Self {
        if server.isEmpty { return .local }
        return server == combinedServer ? .combined : .remote
    }
}

extension EnvironmentValues {
    @Entry var librarySourceMenu: LibrarySourceMenu?
}

/// One compact control shares the existing system dock on narrow screens and the header in landscape.
struct LibrarySourceMenu: View {
    struct Server: Identifiable {
        let id: String
        let name: String
    }

    let saved: [Server]
    let discovered: [DiscoveredContentServer]
    @Binding var serverID: String
    @Binding var combinedServer: String
    let manage: (DiscoveredContentServer?, LibraryScope) -> Void
    @Environment(\.appConsoleStyle) private var console
    @ObservedObject private var themeManager = ThemeManager.shared

    @Environment(\.dynamicTypeSize) private var typeSize

    private var scope: LibraryScope { .current(server: serverID, combinedServer: combinedServer) }
    private var active: Server? { saved.first { $0.id == serverID } }

    private func select(_ next: LibraryScope, server: Server? = nil) {
        let selected = server ?? active ?? saved.first
        guard let selection = next.selection(server: selected?.id) else {
            manage(nil, next)
            return
        }
        serverID = selection.serverID
        combinedServer = selection.combinedServer
    }

    var body: some View {
        Menu {
            Picker("Show games", selection: Binding(get: { scope }, set: { select($0) })) {
                ForEach(LibraryScope.allCases) { option in
                    Label(option.title, systemImage: option.symbol).tag(option)
                }
            }
            if !saved.isEmpty {
                Section("Saved servers") {
                    ForEach(saved) { server in
                        Button {
                            select(scope == .combined ? .combined : .remote, server: server)
                        } label: {
                            Label(server.name, systemImage: active?.id == server.id ? "checkmark" : "server.rack")
                        }
                    }
                }
            }
            Section("Nearby") {
                ForEach(discovered) { server in
                    Button { manage(server, scope == .combined ? .combined : .remote) } label: { Label(server.name, systemImage: "network") }
                }
                Button("Add Emulation Server", systemImage: "plus") { manage(nil, scope == .combined ? .combined : .remote) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: scope.symbol)
                if !typeSize.isAccessibilitySize {
                    Text(scope.title).lineLimit(1)
                }
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(console?.ink ?? Color(themeManager.currentPalette.gameLibraryText))
            .frame(minWidth: 44, minHeight: 44)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(scope.title)
        .accessibilityLabel("Library source")
        .accessibilityValue([scope.title, active?.name].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Choose local games, server games or both. Manage nearby servers.")
        .accessibilityIdentifier("library.source")
    }
}
#endif
