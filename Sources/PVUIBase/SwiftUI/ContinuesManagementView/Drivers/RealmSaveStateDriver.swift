import Foundation
import os
import RealmSwift
import Combine
import PVLibrary
import SwiftUI
import PVMediaCache
import PVSettings
import Defaults

public class RealmSaveStateDriver: SaveStateDriver {
    /// The game ID to filter save states by
    public var gameId: String? {
        didSet {
            if oldValue != gameId {
                // Only set up observers if we're actually changing the filter
                // and if initial setup is complete
                if isInitialSetupComplete {
                    setupFilteredObservers()
                    updateSaveStates()
                }
            }
        }
    }

    /// The system ID to filter save states by when no game ID is specified
    private var systemId: String = "" {
        didSet {
            if oldValue != systemId {
                // Only set up observers if we're actually changing the filter
                // and if initial setup is complete
                if isInitialSetupComplete {
                    setupFilteredObservers()
                    updateSaveStates()
                }
            }
        }
    }

    /// The Realm configuration to use for creating Realm instances
    private let realmConfiguration: Realm.Configuration

    private var notificationToken: NotificationToken?

    /// Cache for save state view models to avoid repeated conversions
    private var viewModelCache: [String: SaveStateRowViewModel] = [:]

    /// Cache for thumbnail images to avoid repeated loading
    private var imageCache: [String: SwiftUI.Image] = [:]

    /// Queue for background processing
    private let processingQueue = DispatchQueue(label: "com.provenance.saveStateDriver.processing", qos: .userInitiated)

    /// Lock for thread-safe access to caches
    private let cacheLock = OSAllocatedUnfairLock<Void>(initialState: ())

    /// Publisher for save state changes
    public let saveStatesSubject = CurrentValueSubject<[SaveStateRowViewModel], Never>([])
    public var saveStatesPublisher: AnyPublisher<[SaveStateRowViewModel], Never> {
        saveStatesSubject.eraseToAnyPublisher()
    }

    /// Publisher for number of saves
    public var numberOfSavesPublisher: AnyPublisher<Int, Never> {
        saveStatesPublisher.map { $0.count }.eraseToAnyPublisher()
    }

    /// Publisher for total size of all save states
    public var savesSizePublisher: AnyPublisher<UInt64, Never> {
        saveStatesSubject.map { [weak self] saveStates in
            guard let self = self else { return 0 }

            // Use cached size calculation if available
            let ids = saveStates.map { $0.id }
            return self.calculateTotalSize(for: ids)
        }.eraseToAnyPublisher()
    }

    /// Cache for save state sizes to avoid repeated calculations
    private var sizeCache: [String: UInt64] = [:]

    /// The newest filter or Realm change wins, even if a previous load is
    /// already waiting to publish on the main queue.
    private let latestLoad = OSAllocatedUnfairLock(initialState: UUID())

    /// Flag to indicate if initial setup is complete
    private var isInitialSetupComplete = false

    /// Initialize with a specific Realm instance
    /// - Parameter realm: The Realm instance to use
    public init(realm: Realm) {
        /// Store the configuration from the provided Realm
        self.realmConfiguration = realm.configuration

        // Don't set up observers or update save states until explicitly requested
        // This prevents loading all save states on initialization
        isInitialSetupComplete = true
    }

    /// Initialize with a Realm configuration
    /// - Parameter configuration: The Realm configuration to use
    public init(configuration: Realm.Configuration) {
        self.realmConfiguration = configuration

        // Don't set up observers or update save states until explicitly requested
        // This prevents loading all save states on initialization
        isInitialSetupComplete = true
    }

    /// Default initializer that uses the default Realm configuration
    public convenience init() {
        self.init(configuration: Realm.Configuration.defaultConfiguration)
    }

    /// Deinitialize the driver
    deinit {
        notificationToken?.invalidate()
    }

    /// Get a thread-specific Realm instance using the stored configuration
    private func realm() -> Realm {
        do {
            return try Realm(configuration: realmConfiguration)
        } catch {
            /// If we can't create a Realm with the stored configuration, fall back to the configured default
            ELOG("Failed to create Realm with stored configuration: \(error.localizedDescription)")
            do {
                return try Realm(configuration: RealmConfiguration.realmConfig)
            } catch {
                /// This should never happen in practice, but we need to handle it
                fatalError("Failed to create Realm: \(error.localizedDescription)")
            }
        }
    }

    /// Get the current filtered query based on game ID and system ID
    private func getFilteredQuery(gameId: String?, systemId: String) -> Results<PVSaveState> {
        let realm = self.realm()
        var results = realm.objects(PVSaveState.self)

        // Apply game filter if specified
        if let gameId {
            results = results.filter("game.id == %@", gameId)
        }
        // Apply system filter if no game filter is specified and system filter is set
        else if !systemId.isEmpty {
            results = results.filter("game.systemIdentifier == %@", systemId)
        }

        return results
    }

    /// Setup observers for the filtered save states
    private func setupFilteredObservers() {
        // Cancel any existing notification token
        notificationToken?.invalidate()

        // Get the filtered query
        let results = getFilteredQuery(gameId: gameId, systemId: systemId)
        // Resolve Realm change indices against the exact collection version
        // delivered to this callback. Only value IDs enter the cache lock.
        notificationToken = results.observe { [weak self] changes in
            guard let self else { return }
            switch changes {
            case .initial:
                break
            case .update(let collection, let deletions, let insertions, let modifications):
                if deletions.isEmpty {
                    let ids = Set(insertions + modifications).map { collection[$0].id }
                    self.cacheLock.withLock {
                        for id in ids {
                            self.viewModelCache.removeValue(forKey: id)
                            self.sizeCache.removeValue(forKey: id)
                        }
                    }
                } else {
                    self.clearCaches()
                }
            case .error(let error):
                ELOG("Error observing save states: \(error)")
                self.clearCaches()
            }
            self.updateSaveStates()
        }
    }

    /// Clears all caches
    private func clearCaches() {
        cacheLock.withLock {
            viewModelCache.removeAll()
            sizeCache.removeAll()
            // Keep image cache as images are unlikely to change
        }
    }

    /// Calculate the total size for a set of save state IDs
    /// - Parameter ids: The IDs of the save states to calculate the total size for
    /// - Returns: The total size of the save states in bytes
    private func calculateTotalSize(for ids: [String]) -> UInt64 {
        let cached = cacheLock.withLock { sizeCache }
        var totalSize: UInt64 = 0
        var missingIds: [String] = []
        for id in ids {
            if let size = cached[id] {
                totalSize += size
            } else {
                missingIds.append(id)
            }
        }

        // If we have missing IDs, fetch them from Realm (outside lock to avoid holding lock during I/O)
        if !missingIds.isEmpty {
            let realm = self.realm()
            let saveStates = realm.objects(PVSaveState.self).filter("id IN %@", missingIds)
            for saveState in saveStates {
                let size = saveState.size
                let id = saveState.id
                cacheLock.withLock { sizeCache[id] = size }
                totalSize += size
            }
        }
        return totalSize
    }

    /// Keep Realm and file access on the serial processing queue. PVSaveState.size
    /// already populates the cache used by sizeAsync, so no second pass is needed.
    private func updateSaveStates() {
        guard isInitialSetupComplete else { return }
        let load = UUID()
        latestLoad.withLock { $0 = load }
        processingQueue.async { [weak self, gameId, systemId] in
            guard let self, self.latestLoad.withLock({ $0 == load }) else { return }
            let results = self.getFilteredQuery(gameId: gameId, systemId: systemId)
            let snapshots = self.snapshots(from: results, load: load)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.latestLoad.withLock({ $0 == load }) else { return }
                let rows = snapshots.map(self.viewModel)
                self.saveStatesSubject.send(rows)
            }
        }
    }

    /// Get all save states
    /// - Returns: An array of SaveStateRowViewModel objects
    public func getAllSaveStates() -> [SaveStateRowViewModel] {
        // Get the filtered query
        let results = getFilteredQuery(gameId: gameId, systemId: systemId)

        return snapshots(from: results).map(viewModel)
    }

    /// A complete row can be published without carrying Realm objects or
    /// accessing observable properties on the processing queue.
    private struct RowSnapshot: Sendable {
        let id: String
        let gameID: String
        let title: String
        let date: Date
        let image: SwiftUI.Image
        let description: String?
        let isAutosave: Bool
        let isPinned: Bool
        let isFavorite: Bool
        let size: UInt64
        let coreVersion: String?
        let coreIdentifier: String?
    }

    private func snapshots(from results: Results<PVSaveState>, load: UUID? = nil) -> [RowSnapshot] {
        var rows: [RowSnapshot] = []
        for realmSaveState in results {
            if let load, !latestLoad.withLock({ $0 == load }) { break }
            guard let game = realmSaveState.game else { continue }
            let id = realmSaveState.id
            // Get or create the thumbnail image (outside lock to avoid holding lock during I/O)
            let thumbnailImage: SwiftUI.Image

            if let cachedImage = cacheLock.withLock({ imageCache[id] }) {
                thumbnailImage = cachedImage
            } else {
                // Try to get the image from the save state
                if let uiImage = realmSaveState.fetchUIImage() {
                    thumbnailImage = .init(uiImage: uiImage)
                    cacheLock.withLock { imageCache[id] = thumbnailImage }
                } else {
                    // Use the game title for the missing artwork
                    let gameTitle = realmSaveState.game?.title ?? "Deleted"
                    let ratio = 1.0

//                    // Generate a cache key for the missing artwork
//                    let artworkStyle = Defaults[.missingArtworkStyle].description
//                    let missingArtworkKey = "missing_artwork_\(gameTitle)_\(ratio)_\(artworkStyle)"
//
//                    // Check if the missing artwork is already in PVMediaCache
//                    if PVMediaCache.fileExists(forKey: missingArtworkKey) {
//                        var cachedImage: UIImage?
//                        let semaphore = DispatchSemaphore(value: 0)
//
//                        PVMediaCache.shareInstance().image(forKey: missingArtworkKey) { _, image in
//                            cachedImage = image
//                            semaphore.signal()
//                        }
//
//                        _ = semaphore.wait(timeout: .now() + 0.5)
//
//                        if let image = cachedImage {
//                            thumbnailImage = .init(uiImage: image)
//                        } else {
//                            // Fallback to generating a new image
//                            let missingImage = UIImage.missingArtworkImage(gameTitle: gameTitle, ratio: 1)
//                            thumbnailImage = .init(uiImage: missingImage)
//
//                            // Cache the generated image
//                            try? PVMediaCache.writeImage(toDisk: missingImage, withKey: missingArtworkKey)
//                        }
//                    } else {
                        // Generate a new missing artwork image
                    let missingImage = UIImage.missingArtworkImage(gameTitle: gameTitle, ratio: ratio)
                        thumbnailImage = .init(uiImage: missingImage)

                        // Cache the generated image
//                        try? PVMediaCache.writeImage(toDisk: missingImage, withKey: missingArtworkKey)
//                    }

                    cacheLock.withLock { imageCache[id] = thumbnailImage }
                }
            }

            // PVFile.size may do I/O and write to Realm. Never hold the cache
            // lock across that work (#2982).
            let size = realmSaveState.size
            rows.append(RowSnapshot(
                id: id, gameID: game.id, title: game.title, date: realmSaveState.date,
                image: thumbnailImage, description: realmSaveState.userDescription,
                isAutosave: realmSaveState.isAutosave, isPinned: realmSaveState.isPinned,
                isFavorite: realmSaveState.isFavorite, size: size,
                coreVersion: realmSaveState.createdWithCoreVersion, coreIdentifier: realmSaveState.core?.identifier
            ))
        }
        return rows
    }

    private func viewModel(for row: RowSnapshot) -> SaveStateRowViewModel {
        if let cached = cacheLock.withLock({ viewModelCache[row.id] }) { return cached }
        let model = SaveStateRowViewModel(
            id: row.id, gameID: row.gameID, gameTitle: row.title, saveDate: row.date,
            thumbnailImage: row.image, description: row.description, isAutoSave: row.isAutosave,
            isPinned: row.isPinned, isFavorite: row.isFavorite, size: row.size,
            createdWithCoreVersion: row.coreVersion, coreIdentifier: row.coreIdentifier
        )
        return cacheLock.withLock {
            if let cached = viewModelCache[row.id] { return cached }
            sizeCache[row.id] = row.size
            viewModelCache[row.id] = model
            return model
        }
    }

    /// Get save states for a specific game ID
    /// - Parameter gameID: The ID of the game to get save states for
    /// - Returns: An array of SaveStateRowViewModel objects
    public func getSaveStates(forGameId gameID: String) -> [SaveStateRowViewModel] {
        // Get a thread-local Realm instance
        let realm = self.realm()
        return snapshots(from: realm.objects(PVSaveState.self).filter("game.id == %@", gameID)).map(viewModel)
    }
}

// MARK: - Editing save states
extension RealmSaveStateDriver {
    /// Never publish an observable change while holding the cache lock.
    @MainActor
    private func publishEdit(id: String, apply: (SaveStateRowViewModel) -> Void) {
        let cached = cacheLock.withLock { viewModelCache[id] }
        let rows = saveStatesSubject.value
        if let cached { apply(cached) }
        guard let visible = rows.first(where: { $0.id == id }) else { return }
        if visible !== cached { apply(visible) }
        saveStatesSubject.send(rows)
    }

    /// Update the description of a save state
    /// - Parameters:
    ///   - saveStateId: The ID of the save state to update
    ///   - description: The new description
    public func updateDescription(saveStateId: String, description: String?) {
        processingQueue.async { [weak self] in
            guard let self = self else { return }

            // Get a thread-local Realm instance
            let realm = self.realm()

            guard let saveState = realm.object(ofType: PVSaveState.self, forPrimaryKey: saveStateId) else { return }

            // Only update if the value is actually changing
            guard saveState.userDescription != description else { return }

            do {
                try realm.write {
                    saveState.userDescription = description
                }
            } catch {
                ELOG("Failed to save metadata: \(error)")
                return
            }

            Task { @MainActor [weak self] in
                self?.publishEdit(id: saveStateId) { $0.description = description ?? "" }
            }
        }
    }

    /// Set the pin status of a save state
    /// - Parameters:
    ///   - saveStateId: The ID of the save state to update
    ///   - isPinned: The new pin status
    public func setPin(saveStateId: String, isPinned: Bool) {
        processingQueue.async { [weak self] in
            guard let self = self else { return }

            // Get a thread-local Realm instance
            let realm = self.realm()

            guard let saveState = realm.object(ofType: PVSaveState.self, forPrimaryKey: saveStateId) else { return }

            // Only update if the value is actually changing
            guard saveState.isPinned != isPinned else { return }

            do {
                try realm.write {
                    saveState.isPinned = isPinned
                }
            } catch {
                ELOG("Failed to save metadata: \(error)")
                return
            }

            Task { @MainActor [weak self] in
                self?.publishEdit(id: saveStateId) { $0.isPinned = isPinned }
            }
        }
    }

    /// Set the favorite status of a save state
    /// - Parameters:
    ///   - saveStateId: The ID of the save state to update
    ///   - isFavorite: The new favorite status
    public func setFavorite(saveStateId: String, isFavorite: Bool) {
        processingQueue.async { [weak self] in
            guard let self = self else { return }

            // Get a thread-local Realm instance
            let realm = self.realm()

            guard let saveState = realm.object(ofType: PVSaveState.self, forPrimaryKey: saveStateId) else { return }

            // Only update if the value is actually changing
            guard saveState.isFavorite != isFavorite else { return }

            do {
                try realm.write {
                    saveState.isFavorite = isFavorite
                }
            } catch {
                ELOG("Failed to save metadata: \(error)")
                return
            }

            Task { @MainActor [weak self] in
                self?.publishEdit(id: saveStateId) { $0.isFavorite = isFavorite }
            }
        }
    }

    public func share(saveStateId: String) -> URL? {
        // Get a thread-local Realm instance
        let realm = self.realm()

        guard let saveState = realm.object(ofType: PVSaveState.self, forPrimaryKey: saveStateId) else { return nil }
        return saveState.file?.url
    }

    public func update(saveState: SaveStateRowViewModel) {
        processingQueue.async { [weak self] in
            guard let self = self else { return }

            // Get a thread-local Realm instance
            let realm = self.realm()

            guard let realmSaveState = realm.object(ofType: PVSaveState.self, forPrimaryKey: saveState.id) else { return }

            // Check if any values are actually changing
            let descriptionChanged = realmSaveState.userDescription != saveState.description
            let isPinnedChanged = realmSaveState.isPinned != saveState.isPinned
            let isFavoriteChanged = realmSaveState.isFavorite != saveState.isFavorite

            // Only update if something has changed
            guard descriptionChanged || isPinnedChanged || isFavoriteChanged else { return }

            try? realm.write {
                if descriptionChanged {
                    realmSaveState.userDescription = saveState.description
                }
                if isPinnedChanged {
                    realmSaveState.isPinned = saveState.isPinned
                }
                if isFavoriteChanged {
                    realmSaveState.isFavorite = saveState.isFavorite
                }
            }

            // Update cache
            cacheLock.withLock { [weak self] in  self?.viewModelCache[saveState.id] = saveState }

            // Update UI on main thread
            Task { @MainActor in
                // Instead of sending the entire value, update just the affected item
                var currentSaveStates = self.saveStatesSubject.value
                if let index = currentSaveStates.firstIndex(where: { $0.id == saveState.id }) {
                    currentSaveStates[index] = saveState
                    self.saveStatesSubject.send(currentSaveStates)
                }
            }
        }
    }

    public func delete(saveStates: [SaveStateRowViewModel]) {
        processingQueue.async { [weak self] in
            guard let self = self else { return }

            // Get a thread-local Realm instance
            let realm = self.realm()

            let ids = saveStates.map { $0.id }
            let realmSaveStates = realm.objects(PVSaveState.self).filter("id IN %@", ids)

            try? realm.write {
                realm.delete(realmSaveStates)
            }

            // Remove from caches
            cacheLock.withLock {  [weak self] in
                guard let self else { return }
                for id in ids {
                    viewModelCache.removeValue(forKey: id)
                    imageCache.removeValue(forKey: id)
                    sizeCache.removeValue(forKey: id)
                }
            }
        }
    }
}

// MARK: - Loading saved games
extension RealmSaveStateDriver {
    public func loadSaveStates(forGameId gameID: String) {
        processingQueue.async { [weak self] in
            guard let self = self else { return }

            Task { @MainActor in
                self.systemId = ""
                // Only set up observers if we're changing the game ID
                if self.gameId != gameID {
                    self.gameId = gameID

                    // If property observer didn't trigger (e.g., if we're setting to the same value),
                    // explicitly set up observers and update
                    self.setupFilteredObservers()
                    self.updateSaveStates()
                }
            }
        }
    }

    /// Load all save states for a specific system
    /// If systemID is empty, load save states for all systems
    public func loadAllSaveStates(forSystemID systemID: String = "") {
        processingQueue.async { [weak self] in
            guard let self = self else { return }

            // Clear any game ID filter and set system ID on the main thread
            Task { @MainActor in
                let gameIdChanged = self.gameId != nil
                let systemIdChanged = self.systemId != systemID

                // Clear game ID first to avoid redundant updates
                self.gameId = nil

                // Set system ID - this will trigger setupFilteredObservers via the property observer
                // only if the system ID is different
                self.systemId = systemID

                // If neither property observer triggered (e.g., if we're setting to the same values),
                // explicitly set up observers and update
                if !gameIdChanged && !systemIdChanged {
                    self.setupFilteredObservers()
                    self.updateSaveStates()
                }
            }
        }
    }
}

// MARK: - Preview Support
@available(iOS 17.0, tvOS 17.0, watchOS 7.0, *)
extension RealmSaveStateDriver {
    /// Create a preview-friendly driver that doesn't use async methods
    /// This is used for SwiftUI previews which don't support async/await
    public static func previewDriver() -> any SaveStateDriver {
        // Use the mock driver for previews
        return MockSaveStateDriver(mockData: true)
    }
}

// MARK: - Preview Support
extension SaveStateRowViewModel {
    /// Create a preview-friendly view model
    /// This is used for SwiftUI previews which don't support async/await
    public static func previewViewModel() -> SaveStateRowViewModel {
        return SaveStateRowViewModel(
            id: UUID().uuidString,
            gameID: "preview-game",
            gameTitle: "Preview Game",
            saveDate: Date(),
            thumbnailImage: Image(systemName: "gamecontroller"),
            description: "Preview Save State",
            isAutoSave: false,
            isPinned: false,
            isFavorite: true,
            size: 1024 * 1024 // 1MB
        )
    }
}
