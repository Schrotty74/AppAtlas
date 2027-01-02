import AppKit
import Foundation
import Testing
@testable import AppAtlas

extension CatalogManagementTests {
    @Test
    func iconStorePreparesCacheDirectoriesWithoutSavingAnIcon() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let iconStore = IconStore(rootURL: directory)

        try iconStore.prepareDirectories()

        #expect(
            FileManager.default.fileExists(
                atPath: directory.appendingPathComponent("Icons").path
            )
        )
        #expect(
            FileManager.default.fileExists(
                atPath: directory.appendingPathComponent("IconThumbnails").path
            )
        )
        try? FileManager.default.removeItem(at: directory)
    }

    @Test
    func iconStoreKeepsOriginalAndThumbnailOutsideCatalogJSON() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let iconStore = IconStore(rootURL: directory)
        let appID = UUID()
        let icon = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        ))

        let fileName = try iconStore.save(icon, for: appID)
        let original = iconStore.data(fileName: fileName, thumbnail: false)
        let thumbnail = iconStore.data(fileName: fileName, thumbnail: true)

        #expect(original != nil)
        #expect(thumbnail != nil)
        #expect(
            FileManager.default.fileExists(
                atPath: directory
                    .appendingPathComponent("Icons")
                    .appendingPathComponent(fileName)
                    .path
            )
        )
        #expect(
            FileManager.default.fileExists(
                atPath: directory
                    .appendingPathComponent("IconThumbnails")
                    .appendingPathComponent(fileName)
                    .path
            )
        )
        try? FileManager.default.removeItem(at: directory)
    }

    @Test
    func rejectsTinyImageAsAppIcon() throws {
        #expect(
            !IconQualityInspector.isLikelyAppIcon(
                try #require(Data(base64Encoded:
                    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
                ))
            )
        )
    }

    @Test
    func transparentWhitePixelsDoNotMakeIconTooBright() throws {
        let size = NSSize(width: 128, height: 128)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.withAlphaComponent(0.04).setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        NSColor.black.setFill()
        NSBezierPath(
            ovalIn: NSRect(x: 56, y: 56, width: 16, height: 16)
        ).fill()
        image.unlockFocus()

        let tiff = try #require(image.tiffRepresentation)
        let png = try #require(IconImageConverter.compactPNG(from: tiff))

        #expect(IconQualityInspector.isLikelyAppIcon(png))
    }

    @Test
    func onlineIconChecksRequireQualityAndIconLikeURLs() throws {
        let iconData = try #require(Data(base64Encoded: """
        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
        """))

        #expect(IconQualityInspector.isLikelyOnlineAppIcon(iconData))
        #expect(
            WebMetadataLookup.isLikelyIconURL(
                try #require(
                    URL(string: "https://example.com/assets/app-icon.png")
                )
            )
        )
        #expect(
            !WebMetadataLookup.isLikelyIconURL(
                try #require(
                    URL(string: "https://example.com/images/screenshot.png")
                )
            )
        )
        #expect(
            !WebMetadataLookup.isLikelyIconURL(
                try #require(
                    URL(string: "https://example.com/images/banner-logo.png")
                )
            )
        )
        let nextAbsoluteURL = try #require(URL(
            string: "https://example.com/_next/image?url=https%3A%2F%2Fcdn.example.com%2Fassets%2Fapp-icon.svg&w=256&q=75"
        ))
        let nextRelativeURL = try #require(URL(
            string: "https://example.com/_next/image?url=%2Fassets%2Fproduct-icon.png&w=512&q=80"
        ))
        let regularURL = try #require(URL(
            string: "https://example.com/_assets/app-icon.png?w=512"
        ))

        #expect(
            OnlineIconLoader.imageSourceURL(from: nextAbsoluteURL)
                .absoluteString == "https://cdn.example.com/assets/app-icon.svg"
        )
        #expect(
            OnlineIconLoader.imageSourceURL(from: nextRelativeURL)
                .absoluteString == "https://example.com/assets/product-icon.png"
        )
        #expect(
            OnlineIconLoader.imageSourceURL(from: regularURL)
                .absoluteString == regularURL.absoluteString
        )
        #expect(
            OnlineIconLoader.cacheKey(
                for: try #require(URL(
                    string: "https://example.com/assets/app-icon.png#preview"
                ))
            ) == "https://example.com/assets/app-icon.png"
        )
        #expect(
            WebMetadataLookup.isLikelyIconURL(
                OnlineIconLoader.imageSourceURL(from: nextAbsoluteURL)
            )
        )
    }

    @Test @MainActor
    func automaticOnlineIconsAreNotReusedAcrossDifferentApps() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        store.add([
            AppEntry(
                name: "Adobe Photoshop",
                category: "Grafik",
                subcategory: "Adobe",
                files: []
            ),
            AppEntry(
                name: "Adobe Lightroom Classic",
                category: "Grafik",
                subcategory: "Adobe",
                files: []
            )
        ])
        let iconData = try #require(testIconData())
        let photoshopID = try #require(
            store.apps.first { $0.name == "Adobe Photoshop" }?.id
        )
        let lightroomID = try #require(
            store.apps.first { $0.name == "Adobe Lightroom Classic" }?.id
        )

        #expect(store.applyIconData(iconData, to: photoshopID))
        #expect(!store.applyIconData(iconData, to: lightroomID))
        #expect(
            store.apps.first { $0.id == photoshopID }?.iconOrigin == .website
        )
        #expect(
            store.apps.first { $0.id == lightroomID }?.hasIcon == false
        )
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func automaticOnlineIconCanBeSharedBySameHomepageFamily() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let homepage = try #require(URL(string: "https://cinebench.net/"))
        let iconData = try #require(testIconData())
        let cinebench2024 = AppEntry(
            name: "Cinebench 2024",
            category: "Benchmark",
            subcategory: "",
            homepage: homepage,
            files: []
        )
        let cinebenchR23 = AppEntry(
            name: "CinebenchR23",
            category: "Benchmark",
            subcategory: "",
            homepage: homepage,
            files: []
        )
        store.add([cinebench2024, cinebenchR23])

        #expect(store.applyIconData(iconData, to: cinebenchR23.id))
        #expect(store.applyIconData(iconData, to: cinebench2024.id))
        #expect(
            store.apps.first { $0.id == cinebench2024.id }?.iconOrigin
                == .website
        )
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func automaticOnlineIconReplacesLowQualityPlaceholderOnly() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let placeholderIcon = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        ))
        let goodIcon = try #require(testIconData())
        let placeholderApp = AppEntry(
            name: "Cinebench 2024",
            category: "Benchmark",
            subcategory: "",
            iconData: placeholderIcon,
            files: []
        )
        let goodIconApp = AppEntry(
            name: "Cinebench R23",
            category: "Benchmark",
            subcategory: "",
            iconData: goodIcon,
            files: []
        )
        store.add([placeholderApp, goodIconApp])

        #expect(
            store.applyIconData(
                goodIcon,
                to: placeholderApp.id
            )
        )
        #expect(
            !store.applyIconData(
                goodIcon,
                to: goodIconApp.id
            )
        )
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func automaticOnlineIconReplacesMissingStoredIconReference() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let app = AppEntry(
            name: "Cinebench 2024",
            category: "Benchmark",
            subcategory: "",
            iconFileName: "missing-icon.png",
            files: [],
            userCustomizations: UserCustomizations(icon: true),
            iconOrigin: .manual
        )
        let iconData = try #require(testIconData())
        store.add([app])

        #expect(store.applyIconData(iconData, to: app.id))
        #expect(
            store.apps.first { $0.id == app.id }?.iconOrigin == .website
        )
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test
    func repositoryPagesAreMetadataSourcesButNotGenericIconSources() throws {
        let github = try #require(URL(string: "https://github.com/example/app"))
        let gitlab = try #require(URL(string: "https://gitlab.com/example/app"))
        let aggregator = try #require(
            URL(string: "https://alternativeto.net/software/example/")
        )

        #expect(OfficialWebsiteLookup.isOfficialCandidate(github))
        #expect(OfficialWebsiteLookup.isOfficialCandidate(gitlab))
        #expect(!OfficialWebsiteLookup.allowsGenericWebsiteIcon(github))
        #expect(!OfficialWebsiteLookup.allowsGenericWebsiteIcon(gitlab))
        #expect(!OfficialWebsiteLookup.isOfficialCandidate(aggregator))
    }

    @Test
    func convertsDroppedImageToCompactPNG() throws {
        let source = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        ))
        let converted = try #require(
            IconImageConverter.compactPNG(from: source)
        )

        #expect(converted.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(converted.count <= IconImageConverter.maximumStoredBytes)
        #expect(converted == source)
    }
}
