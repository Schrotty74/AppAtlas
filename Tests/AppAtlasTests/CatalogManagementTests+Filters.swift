import Foundation
import Testing
@testable import AppAtlas

extension CatalogManagementTests {
    @Test @MainActor
    func needsReviewFilterShowsOnlyFlaggedEntries() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        store.add(
            AppEntry(
                name: "Flagged",
                category: "Test",
                subcategory: "",
                files: [],
                reviewStatus: .needsReview
            )
        )
        store.add(
            AppEntry(
                name: "Confirmed",
                category: "Test",
                subcategory: "",
                files: [],
                reviewStatus: .confirmed
            )
        )
        store.selectedCategory = CatalogStore.needsReviewFilter

        #expect(store.filteredApps.map(\.name) == ["Flagged"])
        #expect(
            store.selectedCollectionTitle == AppLocalization.text("Zu prüfen")
        )
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func catalogSearchIgnoresSelectedCategoryAndMatchesFolderPaths() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        store.add(
            AppEntry(
                name: "SoundBox",
                category: "Audio",
                subcategory: "Player",
                files: []
            )
        )
        store.add(
            AppEntry(
                name: "Capture One",
                category: "Grafik",
                subcategory: "Screenshot",
                files: []
            )
        )
        store.add(
            AppEntry(
                name: "Utility",
                category: "System",
                subcategory: "Werkzeuge",
                files: [
                    LocalAppFile(
                        fileName: "Utility.dmg",
                        fileType: "dmg",
                        sourceCategory: "System",
                        sourceSubcategory: "Werkzeuge",
                        relativePath: "System/Screenshot/Utility.dmg",
                        sizeInBytes: 0,
                        modifiedAt: nil,
                        detectedVersion: nil
                    )
                ]
            )
        )

        store.selectedCategory = "Grafik"
        store.searchText = "soundbox"
        #expect(store.filteredApps.map(\.name) == ["SoundBox"])

        store.searchText = "screen-shot"
        #expect(Set(store.filteredApps.map(\.name)) == Set(["Capture One", "Utility"]))
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func subcategoryFilterShowsOnlyMatchingFolder() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        store.add(
            AppEntry(
                name: "Screenshot App",
                category: "Grafik",
                subcategory: "Screenshot",
                files: [
                    LocalAppFile(
                        fileName: "Screenshot App.dmg",
                        fileType: "dmg",
                        sourceCategory: "Grafik",
                        sourceSubcategory: "Screenshot",
                        relativePath: "Grafik/Screenshot/Screenshot App.dmg",
                        sizeInBytes: 0,
                        modifiedAt: nil,
                        detectedVersion: nil
                    )
                ]
            )
        )
        store.add(
            AppEntry(
                name: "Vector App",
                category: "Grafik",
                subcategory: "Vektor",
                files: [
                    LocalAppFile(
                        fileName: "Vector App.dmg",
                        fileType: "dmg",
                        sourceCategory: "Grafik",
                        sourceSubcategory: "Vektor",
                        relativePath: "Grafik/Vektor/Vector App.dmg",
                        sizeInBytes: 0,
                        modifiedAt: nil,
                        detectedVersion: nil
                    )
                ]
            )
        )
        store.selectedCategory = CatalogStore.subcategoryFilter(
            category: "Grafik",
            subcategory: "Screenshot"
        )

        #expect(store.filteredApps.map(\.name) == ["Screenshot App"])
        #expect(store.selectedCollectionTitle == "Screenshot")
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func folderTreeIncludesEveryNestedFolderAndParentFiltersDescendants() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        store.add(
            AppEntry(
                name: "Nested App",
                category: "Entwicklung",
                subcategory: "Package-Manager",
                files: [
                    LocalAppFile(
                        fileName: "Nested App.dmg",
                        fileType: "dmg",
                        sourceCategory: "Entwicklung",
                        sourceSubcategory: "Package-Manager",
                        relativePath: "Entwicklung/Package-Manager/Homebrew/GUI/Nested App.dmg",
                        sizeInBytes: 0,
                        modifiedAt: nil,
                        detectedVersion: nil
                    )
                ]
            )
        )

        let tree = store.folderTree(for: "Entwicklung")
        let packageManager = tree.first { $0.name == "Package-Manager" }
        let homebrew = packageManager?.children.first { $0.name == "Homebrew" }
        let gui = homebrew?.children.first { $0.name == "GUI" }

        #expect(packageManager?.count == 1)
        #expect(homebrew?.count == 1)
        #expect(gui?.count == 1)

        store.selectedCategory = CatalogStore.subcategoryFilter(
            category: "Entwicklung",
            subcategory: "Package-Manager/Homebrew"
        )
        #expect(store.filteredApps.map(\.name) == ["Nested App"])
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func folderTreeUsesStoredFoldersAndNeverTreatsFilesAsFolders() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        store.add(
            AppEntry(
                name: "Direct App",
                category: "Benchmark",
                subcategory: "",
                files: [
                    LocalAppFile(
                        fileName: "Direct App.dmg",
                        fileType: "dmg",
                        sourceCategory: "Benchmark",
                        sourceSubcategory: "",
                        relativePath: "Benchmark/Direct App.dmg",
                        sizeInBytes: 0,
                        modifiedAt: nil,
                        detectedVersion: nil
                    )
                ]
            )
        )
        store.add(
            AppEntry(
                name: "Nested App",
                category: "Grafik",
                subcategory: "Icons",
                files: [
                    LocalAppFile(
                        fileName: "Nested App.zip",
                        fileType: "zip",
                        sourceCategory: "Grafik",
                        sourceSubcategory: "Icons",
                        relativePath: "Grafik/Icons/Nested App.zip",
                        sizeInBytes: 0,
                        modifiedAt: nil,
                        detectedVersion: nil
                    )
                ]
            )
        )

        #expect(store.folderTree(for: "Benchmark").isEmpty)
        #expect(store.folderTree(for: "Grafik").map(\.name) == ["Icons"])

        store.selectedCategory = CatalogStore.subcategoryFilter(
            category: "Grafik",
            subcategory: "Icons"
        )
        #expect(store.filteredApps.map(\.name) == ["Nested App"])
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func folderTreeIgnoresStoredSubcategoriesThatAreNotRealFolders() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        store.add(
            AppEntry(
                name: "Direct App",
                category: "Benchmark",
                subcategory: "Direct App",
                files: [
                    LocalAppFile(
                        fileName: "Direct App.dmg",
                        fileType: "dmg",
                        sourceCategory: "Benchmark",
                        sourceSubcategory: "Direct App",
                        relativePath: "Benchmark/Direct App.dmg",
                        sizeInBytes: 0,
                        modifiedAt: nil,
                        detectedVersion: nil
                    )
                ]
            )
        )
        store.add(
            AppEntry(
                name: "Manual App",
                category: "Benchmark",
                subcategory: "Manual App",
                files: []
            )
        )

        #expect(store.folderTree(for: "Benchmark").isEmpty)
        store.selectedCategory = "Benchmark"
        #expect(Set(store.filteredApps.map(\.name)) == Set(["Direct App", "Manual App"]))
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test
    func searchMatchesJoinedAndSeparatedWordsGenerally() {
        let app = AppEntry(
            name: "ExampleCapture",
            category: "Grafik",
            subcategory: "Bild Aufnahme",
            files: []
        )

        #expect(app.matchesSearch("example capture"))
        #expect(app.matchesSearch("Bildaufnahme"))
        #expect(app.matchesSearch("capture"))
    }

    @Test @MainActor
    func tagsAreSearchableAndFilterable() {
        let store = makeCatalogStore()
        let screenshotApp = AppEntry(
            name: "Bildschirm Werkzeug",
            summary: "Screenshots aufnehmen",
            category: "Grafik",
            subcategory: "Screenshot",
            tags: ["Screenshot", "Favorit"],
            files: []
        )
        let otherApp = AppEntry(
            name: "Video Werkzeug",
            summary: "Videos bearbeiten",
            category: "Multimedia",
            subcategory: "Video",
            tags: ["Video"],
            files: []
        )

        store.add([screenshotApp, otherApp])
        store.selectedCategory = CatalogStore.tagFilter("Screenshot")

        #expect(screenshotApp.matchesSearch("favorit"))
        #expect(store.tags.map(\.name).contains("Screenshot"))
        #expect(store.filteredApps.map(\.id) == [screenshotApp.id])
        #expect(store.selectedCollectionTitle == "#Screenshot")
    }

    @Test @MainActor
    func catalogStatisticsSummarizeLocalCatalogAndLicenses() throws {
        let licenseStorage = InMemoryLicenseStorage()
        let store = makeCatalogStore(licenseStorage: licenseStorage)
        let validIconData = testIconData()
        #expect(validIconData != nil)
        let licensed = AppEntry(
            name: "Lizenzierte App",
            summary: "Hat eine Beschreibung",
            details: "",
            category: "Office",
            subcategory: "",
            homepage: URL(string: "https://example.invalid"),
            iconData: validIconData,
            files: [
                LocalAppFile(
                    fileName: "Licensed.dmg",
                    fileType: "DMG",
                    sourceCategory: "Office",
                    sourceSubcategory: "",
                    relativePath: "Office/Licensed.dmg",
                    sizeInBytes: 1_500_000,
                    modifiedAt: nil,
                    detectedVersion: nil
                )
            ]
        )
        let incomplete = AppEntry(
            name: "Unvollständige App",
            category: "Office",
            subcategory: "",
            files: [],
            sourceStatus: .manual
        )
        try licenseStorage.save(
            AppLicenseRecord(
                serialNumber: ["TEST", "LICENSE"].joined(separator: "-")
            ),
            for: licensed.id
        )

        try store.replaceCatalog(with: [licensed, incomplete])
        let statistics = store.statistics

        #expect(statistics.totalApps == 2)
        #expect(statistics.appsPerCategory.first?.category == "Office")
        #expect(statistics.appsPerCategory.first?.count == 2)
        #expect(statistics.totalSizeInBytes == 1_500_000)
        #expect(statistics.appsWithoutDescription == 1)
        #expect(statistics.appsWithoutIcon == 1)
        #expect(statistics.appsWithoutHomepage == 1)
        #expect(statistics.appsWithLicenseData == 1)
    }

    @Test
    func searchToleratesSmallTyposInAppNamesOnly() {
        let catalogTool = AppEntry(
            name: "CatalogTool",
            details: "A file manager",
            category: "Network",
            subcategory: "Files",
            files: []
        )
        let displayTool = AppEntry(
            name: "DisplayManager",
            details: "Controls displays",
            category: "System",
            subcategory: "Monitor",
            files: []
        )
        let unrelated = AppEntry(
            name: "Audio Player",
            details: "Creates and edits sound effects",
            category: "Audio",
            subcategory: "Player",
            files: []
        )

        #expect(catalogTool.matchesSearch("CatlogTool"))
        #expect(displayTool.matchesSearch("Display Managr"))
        #expect(!unrelated.matchesSearch("CatlogTool"))
    }
}
