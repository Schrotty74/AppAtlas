import Foundation
import Testing
@testable import AppAtlas

extension CatalogManagementTests {
    @Test
    func scannerStoresCompleteNestedFolderPath() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let nested = root.appendingPathComponent(
            "Entwicklung/Package-Manager/Homebrew",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: nested,
            withIntermediateDirectories: true
        )
        try Data().write(to: nested.appendingPathComponent("Tool.dmg"))

        let result = try VolumeScanner().scan(root)

        #expect(result.files.first?.sourceCategory == "Entwicklung")
        #expect(
            result.files.first?.sourceSubcategory
                == "Package-Manager/Homebrew"
        )
        #expect(result.apps.first?.subcategory == "Package-Manager/Homebrew")
        try? FileManager.default.removeItem(at: root)
    }

    @Test @MainActor
    func rescanUpdatesLegacyShortFolderPathWithoutCreatingDuplicate() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let path = "Entwicklung/Package-Manager/Homebrew/Tool.dmg"
        store.add(
            AppEntry(
                name: "Tool",
                category: "Entwicklung",
                subcategory: "Package-Manager",
                files: [
                    LocalAppFile(
                        fileName: "Tool.dmg",
                        fileType: "dmg",
                        sourceCategory: "Entwicklung",
                        sourceSubcategory: "Package-Manager",
                        relativePath: path,
                        sizeInBytes: 0,
                        modifiedAt: nil,
                        detectedVersion: nil
                    )
                ]
            )
        )
        store.mergeScannedApps([
            AppEntry(
                name: "Tool",
                category: "Entwicklung",
                subcategory: "Package-Manager/Homebrew",
                files: [
                    LocalAppFile(
                        fileName: "Tool.dmg",
                        fileType: "dmg",
                        sourceCategory: "Entwicklung",
                        sourceSubcategory: "Package-Manager/Homebrew",
                        relativePath: path,
                        sizeInBytes: 0,
                        modifiedAt: nil,
                        detectedVersion: nil
                    )
                ]
            )
        ])

        #expect(store.apps.count == 1)
        #expect(store.apps.first?.subcategory == "Package-Manager/Homebrew")
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func catalogRevisionChangesAfterScanAndManualUpdate() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let initialRevision = store.catalogRevision
        store.mergeScannedApps([
            AppEntry(
                name: "Refresh Test",
                category: "System",
                subcategory: "Tools",
                files: []
            )
        ])
        let scanRevision = store.catalogRevision
        var app = try #require(store.apps.first)
        app.summary = "Updated"
        store.update(app)

        #expect(scanRevision > initialRevision)
        #expect(store.catalogRevision > scanRevision)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test
    func scannerKeepsNumberedAppEditionsSeparate() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let category = root.appendingPathComponent(
            "Benchmark",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: category,
            withIntermediateDirectories: true
        )
        for name in [
            "BenchmarkR23.dmg",
            "Benchmark2024_macOS.dmg",
            "Benchmark2026_macOS.dmg"
        ] {
            try Data().write(to: category.appendingPathComponent(name))
        }

        let result = try VolumeScanner().scan(root)

        #expect(result.apps.count == 3)
        #expect(Set(result.apps.map(\.name)) == Set([
            "BenchmarkR23",
            "Benchmark2024",
            "Benchmark2026"
        ]))
        try? FileManager.default.removeItem(at: root)
    }

    @Test @MainActor
    func rescanSplitsPreviouslyMergedNumberedEditions() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let firstPath = "Benchmark/Benchmark2024_macOS.dmg"
        let secondPath = "Benchmark/Benchmark2026_macOS.dmg"
        let makeFile: (String, String) -> LocalAppFile = { name, path in
            LocalAppFile(
                fileName: name,
                fileType: "dmg",
                sourceCategory: "Benchmark",
                sourceSubcategory: "",
                relativePath: path,
                sizeInBytes: 0,
                modifiedAt: nil,
                detectedVersion: nil
            )
        }
        store.add(
            AppEntry(
                name: "Benchmark",
                category: "Benchmark",
                subcategory: "",
                files: [
                    makeFile("Benchmark2024_macOS.dmg", firstPath),
                    makeFile("Benchmark2026_macOS.dmg", secondPath)
                ]
            )
        )

        store.mergeScannedApps([
            AppEntry(
                name: "Benchmark2024",
                category: "Benchmark",
                subcategory: "",
                files: [
                    makeFile("Benchmark2024_macOS.dmg", firstPath)
                ]
            ),
            AppEntry(
                name: "Benchmark2026",
                category: "Benchmark",
                subcategory: "",
                files: [
                    makeFile("Benchmark2026_macOS.dmg", secondPath)
                ]
            )
        ])

        #expect(Set(store.apps.map(\.name)) == Set([
            "Benchmark2024", "Benchmark2026"
        ]))
        #expect(store.apps.allSatisfy { $0.files.count == 1 })
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func loadingCatalogSplitsPreviouslyMergedNumberedEditions() {
        let first = LocalAppFile(
            fileName: "Benchmark2024_macOS.dmg",
            fileType: "dmg",
            sourceCategory: "Benchmark",
            sourceSubcategory: "",
            relativePath: "Benchmark/Benchmark2024_macOS.dmg",
            sizeInBytes: 0,
            modifiedAt: nil,
            detectedVersion: nil
        )
        let second = LocalAppFile(
            fileName: "Benchmark2026_macOS.dmg",
            fileType: "dmg",
            sourceCategory: "Benchmark",
            sourceSubcategory: "",
            relativePath: "Benchmark/Benchmark2026_macOS.dmg",
            sizeInBytes: 0,
            modifiedAt: nil,
            detectedVersion: nil
        )
        let merged = AppEntry(
            name: "Benchmark2024",
            category: "Benchmark",
            subcategory: "",
            files: [first, second]
        )

        let repaired = CatalogStore.splittingMergedEntries(in: [merged])

        #expect(Set(repaired.map(\.name)) == Set([
            "Benchmark2024", "Benchmark2026"
        ]))
        #expect(repaired.allSatisfy { $0.files.count == 1 })
        #expect(repaired.first { $0.name == "Benchmark2024" }?.id == merged.id)
    }

    @Test @MainActor
    func loadingCatalogRepairsSingleEntryLocationFromItsFile() throws {
        let file = LocalAppFile(
            fileName: "Package Tool.app",
            fileType: "app",
            sourceCategory: "Downloads",
            sourceSubcategory: "Package Managers",
            relativePath: "Downloads/Package Managers/Package Tool.app",
            sizeInBytes: 0,
            modifiedAt: nil,
            detectedVersion: nil
        )
        let originalID = UUID()
        let misplaced = AppEntry(
            id: originalID,
            name: "Package Tool",
            summary: "Existing summary",
            details: "Existing description",
            category: "Development",
            subcategory: "Tools",
            homepage: URL(string: "https://example.com"),
            files: [file]
        )

        let repaired = try #require(
            CatalogStore.splittingMergedEntries(in: [misplaced]).first
        )

        #expect(repaired.id == originalID)
        #expect(repaired.category == "Downloads")
        #expect(repaired.subcategory == "Package Managers")
        #expect(repaired.summary == "Existing summary")
        #expect(repaired.details == "Existing description")
        #expect(repaired.homepage == misplaced.homepage)
    }

    @Test
    func scannerNeverMergesSameNamedAppsAcrossFolders() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        for path in [
            "Grafik/Screenshot/Studio.dmg",
            "Audio/Player/Studio.dmg",
            "Entwicklung/Editor/Studio.dmg"
        ] {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data().write(to: url)
        }

        let result = try VolumeScanner().scan(root)

        #expect(result.files.count == 3)
        #expect(result.apps.count == 3)
        #expect(Set(result.apps.map(\.category)) == Set([
            "Grafik", "Audio", "Entwicklung"
        ]))
        #expect(result.apps.flatMap(\.files).count == result.files.count)
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func scannerRepresentsEveryIncludedFileInCatalogEntries() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fileNames = [
            "Werkzeuge/Alpha-One.dmg",
            "Werkzeuge/Alpha_One.pkg",
            "Werkzeuge/Beta2.zip",
            "Werkzeuge/Beta3.zip",
            "Medien/Screenshot Tool.app"
        ]
        for path in fileNames {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if url.pathExtension == "app" {
                try FileManager.default.createDirectory(
                    at: url,
                    withIntermediateDirectories: true
                )
            } else {
                try Data().write(to: url)
            }
        }

        let result = try VolumeScanner().scan(root)
        let representedPaths = result.apps.flatMap(\.files).map(\.relativePath)

        #expect(result.files.count == fileNames.count)
        #expect(representedPaths.count == result.files.count)
        #expect(Set(representedPaths) == Set(result.files.map(\.relativePath)))
        try? FileManager.default.removeItem(at: root)
    }
}
