import Foundation
import Testing
@testable import AppAtlas

extension CatalogManagementTests {
    @Test @MainActor
    func scanDoesNotOverwriteManualIcon() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(persistence: CatalogPersistence(fileURL: fileURL))
        let manual = AppEntry(
            name: "Icon Protection Test",
            category: "Grafik",
            subcategory: "",
            iconFileName: "manual-icon.png",
            files: [],
            userCustomizations: UserCustomizations(icon: true),
            iconOrigin: .manual
        )
        let scanned = AppEntry(
            name: "Icon Protection Test",
            category: "Grafik",
            subcategory: "",
            iconData: Data([1, 2, 3]),
            files: [
                LocalAppFile(
                    fileName: "Icon Protection Test.app",
                    fileType: "app",
                    sourceCategory: "Grafik",
                    sourceSubcategory: "",
                    relativePath: "Grafik/Icon Protection Test.app",
                    sizeInBytes: 0,
                    modifiedAt: nil,
                    detectedVersion: nil,
                    iconData: Data([1, 2, 3])
                )
            ],
            iconOrigin: .localBundle
        )
        defer {
            try? FileManager.default.removeItem(
                at: fileURL.deletingLastPathComponent()
            )
        }
        store.add(manual)

        store.mergeScannedApps([scanned])

        let result = try #require(store.apps.first)
        #expect(result.iconFileName == "manual-icon.png")
        #expect(result.iconOrigin == .manual)
        #expect(result.customizations.icon)
    }

    @Test @MainActor
    func scanDropsEntriesInsideExcludedFolders() throws {
        let previousExcludedDirectories = UserDefaults.standard.object(
            forKey: ScannerSettings.excludedDirectoriesKey
        )
        defer {
            if let previousExcludedDirectories {
                UserDefaults.standard.set(
                    previousExcludedDirectories,
                    forKey: ScannerSettings.excludedDirectoriesKey
                )
            } else {
                UserDefaults.standard.removeObject(
                    forKey: ScannerSettings.excludedDirectoriesKey
                )
            }
        }
        UserDefaults.standard.set(
            "GDrive",
            forKey: ScannerSettings.excludedDirectoriesKey
        )

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let excludedFile = LocalAppFile(
            fileName: "action launcher plugin 4 release.apk",
            fileType: "apk",
            sourceCategory: "GDrive",
            sourceSubcategory: "Handy/Apps",
            relativePath: "GDrive/Handy/Apps/action launcher plugin 4 release.apk",
            sizeInBytes: 0,
            modifiedAt: nil,
            detectedVersion: nil
        )
        let includedFile = LocalAppFile(
            fileName: "Visible Tool.dmg",
            fileType: "dmg",
            sourceCategory: "Tools",
            sourceSubcategory: "",
            relativePath: "Tools/Visible Tool.dmg",
            sizeInBytes: 0,
            modifiedAt: nil,
            detectedVersion: nil
        )
        store.add(
            AppEntry(
                name: "action launcher plugin 4 release",
                category: "GDrive",
                subcategory: "Handy/Apps",
                files: [excludedFile]
            )
        )

        store.mergeScannedApps([
            AppEntry(
                name: "action launcher plugin 4 release",
                category: "GDrive",
                subcategory: "Handy/Apps",
                files: [excludedFile]
            ),
            AppEntry(
                name: "Visible Tool",
                category: "Tools",
                subcategory: "",
                files: [includedFile]
            )
        ])

        #expect(store.apps.map(\.name) == ["Visible Tool"])
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func scanDropsEntriesInsideSelectedExcludedFolderCategories() throws {
        struct BookmarkRecord: Codable {
            let bookmarkData: Data
            let displayPath: String
        }

        let previousExcludedBookmarks = UserDefaults.standard.object(
            forKey: ScannerSettings.excludedFolderBookmarksKey
        )
        defer {
            if let previousExcludedBookmarks {
                UserDefaults.standard.set(
                    previousExcludedBookmarks,
                    forKey: ScannerSettings.excludedFolderBookmarksKey
                )
            } else {
                UserDefaults.standard.removeObject(
                    forKey: ScannerSettings.excludedFolderBookmarksKey
                )
            }
        }

        let records = [
            BookmarkRecord(
                bookmarkData: Data(),
                displayPath: "/ExternalDemo/Backup/Firefox"
            ),
            BookmarkRecord(
                bookmarkData: Data(),
                displayPath: "/ExternalDemo/GDrive"
            )
        ]
        UserDefaults.standard.set(
            try JSONEncoder().encode(records),
            forKey: ScannerSettings.excludedFolderBookmarksKey
        )

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let excludedFile = LocalAppFile(
            fileName: "Firefox Profile Backup.zip",
            fileType: "zip",
            sourceCategory: "",
            sourceSubcategory: "",
            relativePath: "Profiles/Firefox Profile Backup.zip",
            sizeInBytes: 0,
            modifiedAt: nil,
            detectedVersion: nil
        )
        let includedFile = LocalAppFile(
            fileName: "Visible Tool.dmg",
            fileType: "dmg",
            sourceCategory: "Tools",
            sourceSubcategory: "",
            relativePath: "Tools/Visible Tool.dmg",
            sizeInBytes: 0,
            modifiedAt: nil,
            detectedVersion: nil
        )

        store.add(
            AppEntry(
                name: "Firefox Profile Backup",
                category: "Firefox",
                subcategory: "Profiles",
                files: [excludedFile]
            )
        )
        #expect(store.appsNeedingWebsiteReview.isEmpty)

        store.mergeScannedApps([
            AppEntry(
                name: "Visible Tool",
                category: "Tools",
                subcategory: "",
                files: [includedFile]
            )
        ])

        #expect(store.apps.map(\.name) == ["Visible Tool"])
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test
    func scansSupportedFilesWithoutChangingThem() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let category = root.appendingPathComponent("Multimedia/Video", isDirectory: true)
        try FileManager.default.createDirectory(at: category, withIntermediateDirectories: true)
        let installer = category.appendingPathComponent("VideoTool-2.1.dmg")
        try Data("unchanged".utf8).write(to: installer)

        let result = try VolumeScanner().scan(root)

        #expect(result.files.count == 1)
        #expect(result.files[0].relativePath == "Multimedia/Video/VideoTool-2.1.dmg")
        #expect(result.files[0].sizeInBytes == 9)
        #expect(result.files[0].modifiedAt != nil)
        #expect(result.files[0].iconData == nil)
        #expect(try String(contentsOf: installer, encoding: .utf8) == "unchanged")
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func scannerAppliesCustomDirectoryExclusions() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        for path in [
            "Tools/Visible.dmg",
            "Archive/Hidden.dmg",
            "Media/Old/Hidden.pkg",
            "Media/New/Visible.pkg"
        ] {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data().write(to: url)
        }

        let result = try VolumeScanner(
            excludedDirectories: ["Archive", "Media/Old"]
        ).scan(root)

        #expect(Set(result.files.map(\.relativePath)) == Set([
            "Tools/Visible.dmg",
            "Media/New/Visible.pkg"
        ]))
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func scannerSettingsNormalizeAndDeduplicateEntries() {
        let parsed = ScannerSettings.parse(
            " Archive \nMedia/Old\nArchive\n\n"
        )

        #expect(parsed == ["Archive", "Media/Old"])
        #expect(
            ScannerSettings.encode(["Media/Old", "Archive", "Archive"])
                == "Archive\nMedia/Old"
        )
    }

    @Test
    func scannerAppliesAndNormalizesFileExtensionExclusions() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        for fileName in ["Application.dmg", "Archive.ISO", "Package.pkg"] {
            try Data().write(to: root.appendingPathComponent(fileName))
        }

        let parsed = ScannerSettings.parseFileExtensions(
            " .ISO \niso\n ZIP\ninvalid value\n"
        )
        let result = try VolumeScanner(
            excludedFileExtensions: parsed
        ).scan(root)

        #expect(parsed == ["iso", "zip"])
        #expect(
            ScannerSettings.encodeFileExtensions([".ISO", "zip", "ISO"])
                == "iso\nzip"
        )
        #expect(Set(result.files.map(\.fileType)) == Set(["dmg", "pkg"]))
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func scannerExcludesDirectlySelectedLocalFolder() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let included = root.appendingPathComponent("Included/App.dmg")
        let excludedFolder = root.appendingPathComponent(
            "Excluded",
            isDirectory: true
        )
        let excluded = excludedFolder.appendingPathComponent("Hidden.dmg")
        for url in [included, excluded] {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data().write(to: url)
        }

        let result = try VolumeScanner(
            excludedDirectoryURLs: [excludedFolder]
        ).scan(root)

        #expect(result.files.map(\.relativePath) == ["Included/App.dmg"])
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func scanExcludesBackupDataAndTechnicalCollections() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let includedDirectory = root.appendingPathComponent(
            "Backup/App-Installer",
            isDirectory: true
        )
        let oldBackupDirectory = root.appendingPathComponent(
            "Backup/Old Disk Backup/Archive",
            isDirectory: true
        )
        let pluginDirectory = root.appendingPathComponent(
            "Entwicklung/Editoren/Plugins",
            isDirectory: true
        )
        let macSoftwareBackupDirectory = root.appendingPathComponent(
            "Backup/Festplatte Diverses Backup/GDrive/Handy/Apps",
            isDirectory: true
        )
        let downloaderConfigDirectory = root.appendingPathComponent(
            "Download/JDownloader 2/cfg",
            isDirectory: true
        )
        let nextPadPluginDirectory = root.appendingPathComponent(
            "Entwicklung/Editoren/NextPad/Plugins",
            isDirectory: true
        )
        let crackReadmeDirectory = root.appendingPathComponent(
            "Grafik/Adobe/Adobe Lightroom Classic/CRACK - README",
            isDirectory: true
        )
        let macosxDirectory = root.appendingPathComponent(
            "__MACOSX",
            isDirectory: true
        )
        for directory in [
            includedDirectory,
            oldBackupDirectory,
            pluginDirectory,
            macSoftwareBackupDirectory,
            downloaderConfigDirectory,
            nextPadPluginDirectory,
            crackReadmeDirectory,
            macosxDirectory
        ] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }

        try Data().write(to: includedDirectory.appendingPathComponent("BackupUtility.dmg"))
        try Data().write(to: includedDirectory.appendingPathComponent("Mail_profile_backup.zip"))
        try Data().write(to: oldBackupDirectory.appendingPathComponent("OldTool.exe"))
        try Data().write(to: pluginDirectory.appendingPathComponent("EditorPlugin.zip"))
        try Data().write(to: macSoftwareBackupDirectory.appendingPathComponent("AndroPods.apk"))
        try Data().write(to: downloaderConfigDirectory.appendingPathComponent("downloadList194.zip"))
        try Data().write(to: nextPadPluginDirectory.appendingPathComponent("ComparePlus.zip"))
        try Data().write(to: crackReadmeDirectory.appendingPathComponent("Offline Crack.dmg"))
        try Data().write(to: macosxDirectory.appendingPathComponent("ArchiveHelper.dmg"))

        let result = try VolumeScanner().scan(root)

        #expect(result.files.map(\.fileName) == ["BackupUtility.dmg"])
        #expect(result.apps.map(\.name) == ["BackupUtility"])
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func scanKeepsBackupApplicationsOutsideBackupArchives() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let category = root.appendingPathComponent("Backup", isDirectory: true)
        try FileManager.default.createDirectory(at: category, withIntermediateDirectories: true)
        try Data().write(to: category.appendingPathComponent("Backup To Go.dmg"))
        try Data().write(to: category.appendingPathComponent("AOMEI Backupper.zip"))

        let result = try VolumeScanner().scan(root)

        #expect(Set(result.files.map(\.fileName)) == Set([
            "Backup To Go.dmg",
            "AOMEI Backupper.zip"
        ]))
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func scanKeepsRealAppsFromReferenceComparison() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let appBundle = root.appendingPathComponent(
            "Backup/Backup To Go 2.app",
            isDirectory: true
        )
        let appInternalResource = appBundle.appendingPathComponent(
            "Contents/Resources/InternalHelper.dmg"
        )
        let files = [
            "Backup/App-Installer/AppStateSaver.dmg",
            "Multimedia/Audio/Radiola-12.2.0.dmg",
            "Hardware/Monitor/Atoll.2.2.0.dmg",
            "Download/Harbor-1.2.10.dmg"
        ]
        try FileManager.default.createDirectory(
            at: appInternalResource.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data().write(to: appInternalResource)
        for path in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data().write(to: url)
        }

        let result = try VolumeScanner().scan(root)
        let paths = Set(result.files.map(\.relativePath))

        #expect(paths.contains("Backup/Backup To Go 2.app"))
        #expect(!paths.contains("Backup/Backup To Go 2.app/Contents/Resources/InternalHelper.dmg"))
        #expect(paths.contains("Backup/App-Installer/AppStateSaver.dmg"))
        #expect(paths.contains("Multimedia/Audio/Radiola-12.2.0.dmg"))
        #expect(paths.contains("Hardware/Monitor/Atoll.2.2.0.dmg"))
        #expect(paths.contains("Download/Harbor-1.2.10.dmg"))
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func scannerHandlesLargeFlatCollectionEfficiently() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let category = root.appendingPathComponent("Grafik", isDirectory: true)
        try FileManager.default.createDirectory(
            at: category,
            withIntermediateDirectories: true
        )
        for index in 0..<3_000 {
            try Data().write(
                to: category.appendingPathComponent("Data-\(index).txt")
            )
        }
        for index in 0..<263 {
            try Data().write(
                to: category.appendingPathComponent("App-\(index).dmg")
            )
        }

        let startedAt = Date()
        let result = try VolumeScanner().scan(root)
        let duration = Date().timeIntervalSince(startedAt)

        #expect(result.files.count == 263)
        #expect(duration < 10)
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func extractsIconFromLocalAppBundle() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let appURL = root.appendingPathComponent("Example.app", isDirectory: true)
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(
            at: resources,
            withIntermediateDirectories: true
        )

        let info: [String: Any] = [
            "CFBundleIconFile": "ExampleIcon.png",
            "CFBundleIdentifier": "com.example.app",
            "CFBundleDisplayName": "Example Workspace",
            "NSHumanReadableCopyright":
                "Copyright © 2026 Example Software. All rights reserved."
        ]
        let infoData = try PropertyListSerialization.data(
            fromPropertyList: info,
            format: .xml,
            options: 0
        )
        try infoData.write(to: contents.appendingPathComponent("Info.plist"))

        let png = Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        )
        try #require(png).write(
            to: resources.appendingPathComponent("ExampleIcon.png")
        )

        let iconData = LocalAppIconExtractor().iconData(for: appURL)
        let metadata = LocalAppMetadataExtractor().metadata(for: appURL)

        #expect(iconData?.isEmpty == false)
        #expect(metadata.bundleIdentifier == "com.example.app")
        #expect(metadata.developer == "Example Software")
        #expect(metadata.displayName == "Example Workspace")
        try? FileManager.default.removeItem(at: root)
    }

    @Test
    func scannerUsesBundleDisplayNameForAppRecognition() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let category = root.appendingPathComponent("Grafik", isDirectory: true)
        let appURL = category.appendingPathComponent(
            "Generic Wrapper.app",
            isDirectory: true
        )
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(
            at: contents,
            withIntermediateDirectories: true
        )
        let info: [String: Any] = [
            "CFBundleIdentifier": "com.example.pixelforge",
            "CFBundleDisplayName": "PixelForge"
        ]
        let infoData = try PropertyListSerialization.data(
            fromPropertyList: info,
            format: .xml,
            options: 0
        )
        try infoData.write(to: contents.appendingPathComponent("Info.plist"))

        let result = try VolumeScanner().scan(root)

        #expect(result.files.first?.bundleDisplayName == "PixelForge")
        #expect(result.apps.map(\.name) == ["PixelForge"])
        try? FileManager.default.removeItem(at: root)
    }
}
