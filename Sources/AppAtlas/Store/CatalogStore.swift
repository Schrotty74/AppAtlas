import Foundation

@MainActor
final class CatalogStore: ObservableObject {
    @Published var apps: [AppEntry] = []
    @Published private(set) var importError: String?
    @Published private(set) var persistenceError: String?
    @Published var isEnriching = false
    @Published var isEnrichmentPaused = false
    @Published var refreshingAppIDs: Set<AppEntry.ID> = []
    @Published var enrichmentProgress = ""
    @Published private(set) var pendingTranslation: PendingTranslation?
    @Published private(set) var catalogRevision = 0
    @Published var pendingWebsitePrompt: PendingWebsitePrompt?
    @Published var websiteReviewSummary: WebsiteReviewSummary?
    @Published var searchText = ""
    @Published var selectedCategory: String?
    @Published var selectedAppID: AppEntry.ID?

    private let persistence: CatalogPersistence
    let targetLanguageProvider: @Sendable () -> String
    let licenseStorage: any LicenseStorage
    let homebrewCaskMetadataCache: HomebrewCaskMetadataCache
    let setappCatalogMetadataCache: SetappCatalogMetadataCache
    var enrichmentTask: Task<Void, Never>?
    var lastEnrichmentPersistDate: Date?
    var promptedWebsiteAppIDs: Set<AppEntry.ID> = []
    static let needsReviewFilter = "__needs_review__"
    static let subcategoryFilterPrefix = "__subcategory__:"
    static let tagFilterPrefix = "__tag__:"

    struct FolderNode: Identifiable, Hashable {
        let name: String
        let path: String
        let count: Int
        let children: [FolderNode]

        var id: String { path }
    }

    init(
        persistence: CatalogPersistence = CatalogPersistence(),
        licenseStorage: any LicenseStorage = LicenseKeychainStore.shared,
        homebrewCaskMetadataCache: HomebrewCaskMetadataCache = .shared,
        setappCatalogMetadataCache: SetappCatalogMetadataCache = .shared,
        targetLanguageProvider: @escaping @Sendable () -> String = {
            AppLanguageChoice.current.resolvedLanguage()
        }
    ) {
        self.persistence = persistence
        self.licenseStorage = licenseStorage
        self.homebrewCaskMetadataCache = homebrewCaskMetadataCache
        self.setappCatalogMetadataCache = setappCatalogMetadataCache
        self.targetLanguageProvider = targetLanguageProvider
        loadInitialCatalogSnapshot()
    }

    private func loadInitialCatalogSnapshot() {
        do {
            guard let savedApps = try persistence.load() else {
                return
            }
            let preparedApps = prepareLoadedApps(savedApps)
            apps = preparedApps.apps
            importError = nil
            if preparedApps.needsPersistence {
                Task { @MainActor [weak self] in
                    self?.persist()
                }
            }
        } catch {
            persistenceError = "Der gespeicherte Katalog konnte nicht geladen werden: \(error.localizedDescription)"
        }
    }

    func loadBundledCatalog() async {
        do {
            let persistence = persistence
            if let savedApps = try await Task.detached(
                operation: { try persistence.load() }
            ).value {
                let preparedApps = prepareLoadedApps(savedApps)
                apps = preparedApps.apps
                importError = nil
                if preparedApps.needsPersistence {
                    persist()
                }
                return
            }
        } catch {
            persistenceError = "Der gespeicherte Katalog konnte nicht geladen werden: \(error.localizedDescription)"
        }

        apps = []
        importError = nil
        persist()
    }

    private func prepareLoadedApps(
        _ savedApps: [AppEntry]
    ) -> (apps: [AppEntry], needsPersistence: Bool) {
        let repairedApps = Self.splittingMergedEntries(in: savedApps)
        let enrichedApps = AppMetadataEnricher().enrich(
            repairedApps.filter(CatalogEntryFilter().shouldInclude)
        )
        apps = migrateIcons(in: enrichedApps)
            .sorted(by: Self.sortApps)
        let removedExcludedApps = removeExcludedScanAreaApps()
        let clearedTranslationFlags = clearDescriptionTranslationFlags()
        let removedDuplicateSuggestions = removeDuplicateSuggestions()
        return (
            apps,
            apps != savedApps || removedExcludedApps
                || clearedTranslationFlags
                || removedDuplicateSuggestions
        )
    }

    private func clearDescriptionTranslationFlags() -> Bool {
        pendingTranslation = nil
        var changed = false
        for index in apps.indices {
            var suggestions = apps[index].suggestions
            var appChanged = false
            for suggestionIndex in suggestions.indices where
                suggestions[suggestionIndex].kind == .description
                    && suggestions[suggestionIndex].needsTranslation
            {
                suggestions[suggestionIndex].needsTranslation = false
                appChanged = true
            }
            if appChanged {
                apps[index].reviewSuggestions = suggestions
                changed = true
            }
        }
        return changed
    }

    private func removeDuplicateSuggestions() -> Bool {
        var changed = false
        for index in apps.indices {
            let suggestions = deduplicatedSuggestions(apps[index].suggestions)
            if suggestions.count != apps[index].suggestions.count {
                apps[index].reviewSuggestions = suggestions
                changed = true
            }
        }
        return changed
    }

    static func splittingMergedEntries(in entries: [AppEntry]) -> [AppEntry] {
        entries.flatMap { entry in
            let splitEntries = AppCatalogBuilder().buildEntries(
                from: entry.files
            )
            guard !splitEntries.isEmpty else {
                return [entry]
            }
            let retainedIndex = splitEntries.firstIndex {
                $0.name.normalizedForCatalogSearch
                    == entry.name.normalizedForCatalogSearch
            } ?? 0
            return splitEntries.enumerated().map { index, splitEntry in
                guard index == retainedIndex else {
                    return splitEntry
                }
                var retainedEntry = entry
                retainedEntry.name = splitEntry.name
                retainedEntry.category = splitEntry.category
                retainedEntry.subcategory = splitEntry.subcategory
                retainedEntry.files = splitEntry.files
                return retainedEntry
            }
        }
    }

    func refreshDescriptionTranslations() {
        pendingTranslation = nil
    }

    func add(_ app: AppEntry) {
        add([app])
    }

    func add(_ newApps: [AppEntry]) {
        guard !newApps.isEmpty else {
            return
        }
        let enrichedApps = newApps.map {
            migrateIcon(in: AppMetadataEnricher().enrich($0))
        }
        apps.append(contentsOf: enrichedApps)
        apps.sort(by: Self.sortApps)
        selectedAppID = enrichedApps.last?.id
        persist()
    }

    func update(_ app: AppEntry) {
        guard let index = apps.firstIndex(where: { $0.id == app.id }) else {
            return
        }
        let previous = apps[index]
        var updated = app
        var customizations = previous.customizations
        if app.iconOrigin == .manual
            && (
                previous.iconFileName != app.iconFileName
                    || app.iconData != nil
            )
        {
            customizations.icon = true
        }
        let editedDescription = app.details
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if (previous.summary != app.summary || previous.details != app.details),
           !editedDescription.isEmpty
        {
            customizations.description = true
        }
        if previous.homepage != app.homepage
            || previous.downloadURL != app.downloadURL
            || previous.githubURL != app.githubURL
        {
            customizations.links = true
        }
        updated.userCustomizations = customizations
        updated.metadataSources = previous.metadataSources
        updated.iconOrigin = app.iconOrigin ?? previous.iconOrigin
        let resolvedMetadata = previous.iconFileName != app.iconFileName
            || app.iconData != nil
            || previous.summary != app.summary
            || previous.details != app.details
            || previous.homepage != app.homepage
            || previous.downloadURL != app.downloadURL
            || previous.githubURL != app.githubURL
        updated.reviewSuggestions = resolvedMetadata
            ? []
            : previous.reviewSuggestions
        if resolvedMetadata {
            updated.reviewStatus = .confirmed
        }
        for url in [updated.homepage, updated.githubURL].compactMap({ $0 }) {
            ConfirmedMetadataMatchStore.shared.confirm(
                appName: updated.name,
                url: url
            )
        }
        apps[index] = migrateIcon(in: updated)
        apps.sort(by: Self.sortApps)
        selectedAppID = app.id
        persist()
    }

    func delete(_ app: AppEntry) {
        apps.removeAll { $0.id == app.id }
        IconStore.shared.delete(fileName: app.iconFileName)
        licenseStorage.delete(for: app.id)
        if selectedAppID == app.id {
            selectedAppID = nil
        }
        persist()
    }

    func deleteAll() {
        for app in apps {
            IconStore.shared.delete(fileName: app.iconFileName)
            licenseStorage.delete(for: app.id)
        }
        apps.removeAll()
        selectedAppID = nil
        selectedCategory = nil
        pendingTranslation = nil
        pendingWebsitePrompt = nil
        promptedWebsiteAppIDs.removeAll()
        persist()
    }

    func mergeScannedApps(_ scannedApps: [AppEntry]) {
        websiteReviewSummary = nil
        let policy = excludedScanAreaPolicy()
        let includedScannedApps = scannedApps.filter {
            !hasLocalFileInExcludedScanArea($0, policy: policy)
        }
        let existingApps = apps.filter {
            !hasLocalFileInExcludedScanArea($0, policy: policy)
        }
        let result = CatalogScanReconciler().reconcile(
            existingApps: existingApps,
            scannedApps: includedScannedApps
        )
        let excludedRemovedApps = apps.filter {
            hasLocalFileInExcludedScanArea($0, policy: policy)
        }
        for removedApp in excludedRemovedApps {
            IconStore.shared.delete(fileName: removedApp.iconFileName)
            licenseStorage.delete(for: removedApp.id)
        }
        for removedApp in result.removedApps {
            IconStore.shared.delete(fileName: removedApp.iconFileName)
            licenseStorage.delete(for: removedApp.id)
        }
        apps = result.apps.filter {
            !hasLocalFileInExcludedScanArea($0, policy: policy)
        }
        _ = removeExcludedScanAreaApps()
        apps = migrateIcons(in: apps)
        applyLocalFastScanMetadata()
        apps.sort(by: Self.sortApps)
        persist()
    }

    func replaceCatalog(
        with importedApps: [AppEntry],
        licenses: [UUID: AppLicenseRecord] = [:]
    ) throws {
        let policy = excludedScanAreaPolicy()
        let includedApps = importedApps
            .filter(CatalogEntryFilter().shouldInclude)
            .filter {
                !hasLocalFileInExcludedScanArea($0, policy: policy)
            }
            .sorted(by: Self.sortApps)
        let includedIDs = Set(includedApps.map(\.id))
        try licenseStorage.save(
            licenses.filter { includedIDs.contains($0.key) }
        )
        apps = migrateIcons(in: includedApps)
        selectedAppID = nil
        selectedCategory = nil
        persist()
    }

    func clearPersistenceError() {
        persistenceError = nil
    }

    func exportApps() -> [AppEntry] {
        apps.map { app in
            var exported = app
            exported.iconData = iconData(for: app)
            exported.iconFileName = nil
            return exported
        }
    }

    func persist() {
        do {
            apps = migrateIcons(in: apps)
            try persistence.save(apps)
            persistenceError = nil
            catalogRevision &+= 1
        } catch {
            persistenceError = "Der Katalog konnte nicht gespeichert werden: \(error.localizedDescription)"
        }
    }

    func persistEnrichmentProgressIfNeeded() {
        let now = Date()
        guard lastEnrichmentPersistDate == nil
            || now.timeIntervalSince(lastEnrichmentPersistDate ?? now) >= 2
        else {
            return
        }
        lastEnrichmentPersistDate = now
        persist()
    }

    func excludedScanAreaPolicy() -> ScanExclusionPolicy {
        ScanExclusionPolicy(
            customExcludedDirectories: ScannerSettings.excludedPathHints
        )
    }

    private func hasLocalFileInExcludedScanArea(_ app: AppEntry) -> Bool {
        hasLocalFileInExcludedScanArea(app, policy: excludedScanAreaPolicy())
    }

    func hasLocalFileInExcludedScanArea(
        _ app: AppEntry,
        policy: ScanExclusionPolicy
    ) -> Bool {
        let appPath = [
            app.category,
            app.subcategory,
            app.files.first?.fileName ?? app.name
        ]
        .filter { !$0.isEmpty }
        .joined(separator: "/")
        let appPathComponents = appPath
            .split(separator: "/")
            .map(String.init)
        if policy.shouldExclude(
            url: URL(fileURLWithPath: appPath),
            relativePathComponents: appPathComponents
        ) {
            return true
        }

        return app.files.contains { file in
            let relativePathComponents = file.relativePath
                .split(separator: "/")
                .map(String.init)
            if policy.shouldExclude(
                url: URL(fileURLWithPath: file.relativePath),
                relativePathComponents: relativePathComponents
            ) {
                return true
            }

            let sourcePath = [
                file.sourceCategory,
                file.sourceSubcategory,
                file.fileName
            ]
            .filter { !$0.isEmpty }
            .joined(separator: "/")
            let sourcePathComponents = sourcePath
                .split(separator: "/")
                .map(String.init)
            return policy.shouldExclude(
                url: URL(fileURLWithPath: sourcePath),
                relativePathComponents: sourcePathComponents
            )
        }
    }

    @discardableResult
    private func removeExcludedScanAreaApps() -> Bool {
        let policy = excludedScanAreaPolicy()
        let removedApps = apps.filter {
            hasLocalFileInExcludedScanArea($0, policy: policy)
        }
        guard !removedApps.isEmpty else {
            return false
        }

        let removedIDs = Set(removedApps.map(\.id))
        for removedApp in removedApps {
            IconStore.shared.delete(fileName: removedApp.iconFileName)
            licenseStorage.delete(for: removedApp.id)
        }
        apps.removeAll {
            removedIDs.contains($0.id)
        }
        if let selectedAppID,
           removedIDs.contains(selectedAppID) {
            self.selectedAppID = nil
        }
        return true
    }

    static func sortApps(_ lhs: AppEntry, _ rhs: AppEntry) -> Bool {
        lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
}
