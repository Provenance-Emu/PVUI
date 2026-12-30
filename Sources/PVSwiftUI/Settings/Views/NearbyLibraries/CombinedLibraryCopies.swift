/// Disc sets may have a different primary-file hash after import.
struct LibraryCopyID: Hashable, Sendable {
    let system: String
    let hash: String

    init?(system: String?, hash: String?, importedID: String? = nil) {
        guard let system, let id = importedID ?? hash, !id.isEmpty else { return nil }
        self.system = system
        self.hash = id.uppercased()
    }
}

/// Only the local records in the current search can replace a server result.
/// Keep the server's download action when a matching local record has no file.
struct CombinedLibraryCopies {
    let matches: [LibraryCopyID: [String]]
    let missing: Set<LibraryCopyID>

    init(visible: [LibraryCopyID: [String]], remote: Set<LibraryCopyID>, missing: Set<LibraryCopyID>) {
        let matches = visible.filter { remote.contains($0.key) }
        self.matches = matches
        self.missing = missing.intersection(matches.keys).union(matches.compactMap { $0.value.first?.isEmpty == false ? nil : $0.key })
    }

    /// Disc descriptors require every recorded track to be present.
    static func isIncomplete(_ paths: [String], exists: (String) -> Bool) -> Bool {
        paths.isEmpty || paths.contains { $0.isEmpty || !exists($0) }
    }

    func showsLocal(_ key: LibraryCopyID?) -> Bool {
        guard let key else { return true }
        return !missing.contains(key)
    }

    func showsRemote(_ key: LibraryCopyID?) -> Bool {
        guard let key, matches[key] != nil else { return true }
        return missing.contains(key)
    }
}
