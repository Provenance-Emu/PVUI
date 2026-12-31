#if os(iOS)
import PVLibrary
import PVRealm
import RealmSwift
import SwiftUI

/// Observe local titles only while Combined is visible. Transfers and artwork
/// updates can redraw the server page without walking live Realm objects.
@MainActor
final class CombinedLibraryGames: ObservableObject {
    /// The worker freezes the collection before handing these rows to SwiftUI.
    struct Snapshot: @unchecked Sendable {
        let games: [PVGame]
        let bySystem: [String: [PVGame]]
        let paths: [LibraryCopyID: [String]]

        init(frozenGames: [PVGame] = []) {
            games = frozenGames
            bySystem = Dictionary(grouping: frozenGames, by: \.systemIdentifier)
            var paths: [LibraryCopyID: [String]] = [:]
            for game in frozenGames {
                if let id = LibraryCopyID(system: game.systemIdentifier, hash: game.md5Hash) {
                    let related = game.relatedFiles.map { $0.partialPath }.filter { !$0.isEmpty }
                    paths[id] = [game.file?.partialPath ?? ""] + Array(related)
                }
            }
            self.paths = paths
        }
    }

    @Published private(set) var snapshot = Snapshot()
    private let queue = DispatchQueue(label: "org.provenance.library.combined", qos: .userInitiated)
    private var token: NotificationToken?
    private var generation = 0

    func observe(search: String?) {
        generation &+= 1
        token?.invalidate()
        token = nil
        guard let search, let realm = try? Realm(configuration: RealmConfiguration.realmConfig) else {
            snapshot = Snapshot()
            return
        }

        var games = realm.objects(PVGame.self).filter("isHiddenPatchVariant == false")
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty { games = games.filter("title CONTAINS[c] %@", query) }
        let request = generation
        let fields = Array(Set(GameCellModel.observedKeyPaths + ["file.partialPath", "relatedFiles.partialPath", "isHiddenPatchVariant"]))
        token = games.sorted(byKeyPath: "title", ascending: true).observe(keyPaths: fields, on: queue) { @Sendable [weak self] change in
            let next: Snapshot
            switch change {
            case .initial(let collection), .update(let collection, _, _, _):
                next = Snapshot(frozenGames: Array(collection.freeze()))
            case .error:
                next = Snapshot()
            }
            Task { @MainActor in
                guard let self, self.generation == request else { return }
                self.snapshot = next
            }
        }
    }
}
#endif
