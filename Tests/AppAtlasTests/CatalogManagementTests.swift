import AppKit
import Foundation
import Testing
@testable import AppAtlas

struct CatalogManagementTests {
    @Test
    func helpLinksOpenThePublicManualAndSupportedAIServices() throws {
        #expect(
            AppHelpLinks.manualURL.absoluteString.hasPrefix(
                "https://github.com/Schrotty74/AppAtlas/blob/main/docs/output/pdf/"
            )
        )
        #expect(
            [
                "AppAtlas-Handbuch-DE.pdf",
                "AppAtlas-User-Manual-EN.pdf",
            ].contains { AppHelpLinks.manualURL.absoluteString.hasSuffix($0) }
        )
        #expect(
            AIHelpService.allCases.map(\.url.host) == [
                "chatgpt.com",
                "gemini.google.com",
                "claude.ai"
            ]
        )
        #expect(AIHelpService.allCases.allSatisfy { $0.url.scheme == "https" })
        #expect(
            AppHelpLinks.aiPrompt.hasPrefix(
                "Ich habe AppAtlas gerade zum ersten Mal geöffnet"
            )
        )
        #expect(AppHelpLinks.aiPrompt.contains("„Ordner scannen“"))
        #expect(AppHelpLinks.aiPrompt.contains("„Katalog mit … Apps abgleichen“"))
        #expect(AppHelpLinks.aiPrompt.contains("ohne Lizenzdaten"))
        #expect(
            AppHelpLinks.aiPrompt.contains(
                AppHelpLinks.manualURL.absoluteString
            )
        )
        #expect(!AppHelpLinks.aiPrompt.contains("BEGINN DES APPATLAS-HANDBUCHS"))

        for service in AIHelpService.allCases {
            let resource = service.logoResource
            let url = try #require(
                AppResources.bundle.url(
                    forResource: resource.name,
                    withExtension: resource.extension
                )
            )
            #expect(NSImage(contentsOf: url) != nil)
        }
    }

    @Test
    func updateCheckerComparesGitHubTagsWithBundleVersions() {
        #expect(AppUpdateChecker.isNewerVersion("v1.2.1", than: "1.2.0"))
        #expect(AppUpdateChecker.isNewerVersion("v1.2.1-beta.1", than: "1.2.0"))
        #expect(AppUpdateChecker.isNewerVersion("1.2.0", than: "1.1.9"))
        #expect(AppUpdateChecker.isNewerVersion("v1.2.0-beta.2", than: "1.2.0-beta.1"))
        #expect(AppUpdateChecker.isNewerVersion("v1.2.0-beta.10", than: "1.2.0-beta.2"))
        #expect(AppUpdateChecker.isNewerVersion("v1.2.0", than: "1.2.0-beta.3"))
        #expect(!AppUpdateChecker.isNewerVersion("v1.2.0", than: "1.2.0"))
        #expect(!AppUpdateChecker.isNewerVersion("v1.2.0-beta.3", than: "1.2.0"))
        #expect(!AppUpdateChecker.isNewerVersion("v1.1.1", than: "1.2.0"))
    }

    @Test
    func localDataDirectoriesAreSeparatedByBuildBundleIdentifier() {
        #expect(
            AppLocalDataDirectory.directoryName(
                bundleIdentifier: "at.schrotty.appatlas.dev"
            ) == "AppAtlas-Dev"
        )
        #expect(
            AppLocalDataDirectory.directoryName(
                bundleIdentifier: "at.schrotty.appatlas.beta"
            ) == "AppAtlas-Beta"
        )
        #expect(
            AppLocalDataDirectory.directoryName(
                bundleIdentifier: "at.schrotty.appatlas"
            ) == "AppAtlas"
        )
    }

    @Test
    func automaticLanguageUsesGermanOnlyForDACHRegions() {
        for region in ["DE", "AT", "CH", "LI"] {
            #expect(
                AppLanguageChoice.automatic.resolvedLanguage(
                    regionCode: region
                ) == "de"
            )
        }
        for region in ["US", "GB", "FR", "IT", nil] {
            #expect(
                AppLanguageChoice.automatic.resolvedLanguage(
                    regionCode: region
                ) == "en"
            )
        }
        #expect(
            AppLanguageChoice.german.resolvedLanguage(regionCode: "US") == "de"
        )
        #expect(
            AppLanguageChoice.english.resolvedLanguage(regionCode: "DE") == "en"
        )
    }

    @Test
    func clampsOnlineUpdateConcurrencyToSupportedRange() {
        #expect(OnlineUpdateSettings.sanitized(-1) == 1)
        #expect(OnlineUpdateSettings.sanitized(3) == 3)
        #expect(OnlineUpdateSettings.sanitized(8) == 5)
    }

    @Test
    func extendedOnlineSearchDefaultsToDisabled() {
        let previous = UserDefaults.standard.object(
            forKey: OnlineUpdateSettings.extendedSearchKey
        )
        defer {
            if let previous {
                UserDefaults.standard.set(
                    previous,
                    forKey: OnlineUpdateSettings.extendedSearchKey
                )
            } else {
                UserDefaults.standard.removeObject(
                    forKey: OnlineUpdateSettings.extendedSearchKey
                )
            }
        }
        UserDefaults.standard.removeObject(
            forKey: OnlineUpdateSettings.extendedSearchKey
        )

        #expect(!OnlineUpdateSettings.extendedSearchEnabled)
    }

    @Test
    func processUsageMeasurementProducesPlausibleValues() {
        let result = ProcessUsageMeasurement().result(
            concurrency: 3,
            appCount: 12
        )

        #expect(result.concurrency == 3)
        #expect(result.appCount == 12)
        #expect(result.duration >= 0)
        #expect(result.averageCPUPercent >= 0)
    }

    @Test
    func keepsManualAppsWithoutFiles() {
        let app = AppEntry(
            name: "Manueller Eintrag",
            category: "Test",
            subcategory: "",
            files: [],
            sourceStatus: .manual
        )

        #expect(CatalogEntryFilter().shouldInclude(app))
    }

    @Test
    func recommendsAppsFromLocalMetadata() throws {
        let apps = [
            AppEntry(
                name: "Movie Studio",
                summary: "Videos schneiden und erstellen",
                category: "Multimedia",
                subcategory: "Video",
                keywords: ["Videoschnitt", "Film"],
                files: []
            ),
            AppEntry(
                name: "Backup Tool",
                summary: "Dateien sichern",
                category: "Backup",
                subcategory: "Sicherung",
                files: []
            )
        ]

        let recommendations = CatalogAssistant().localRecommendations(
            query: "Mit welcher App kann ich Videos erstellen?",
            apps: apps
        )

        #expect(recommendations.first?.appName == "Movie Studio")
    }

    @MainActor
    func knownScannedApp(
        name: String,
        fileName: String,
        category: String,
        subcategory: String
    ) -> AppEntry {
        AppEntry(
            name: name,
            category: category,
            subcategory: subcategory,
            files: [
                localFile(
                    named: fileName,
                    category: category,
                    subcategory: subcategory
                )
            ]
        )
    }

    func localFile(
        named fileName: String,
        category: String = "Test",
        subcategory: String = ""
    ) -> LocalAppFile {
        LocalAppFile(
            fileName: fileName,
            fileType: (fileName as NSString).pathExtension.lowercased(),
            sourceCategory: category,
            sourceSubcategory: subcategory,
            relativePath: [category, subcategory, fileName]
                .filter { !$0.isEmpty }
                .joined(separator: "/"),
            sizeInBytes: 0,
            modifiedAt: nil,
            detectedVersion: AppNameNormalizer.detectVersion(in: fileName)
        )
    }

    func testIconData() -> Data? {
        let size = NSSize(width: 128, height: 128)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(
            roundedRect: NSRect(origin: .zero, size: size),
            xRadius: 28,
            yRadius: 28
        ).fill()
        NSColor.white.setFill()
        NSBezierPath(
            ovalIn: NSRect(x: 38, y: 38, width: 52, height: 52)
        ).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation else {
            return nil
        }
        return IconImageConverter.compactPNG(from: tiff)
    }

    @MainActor
    func makeCatalogStore(
        persistence: CatalogPersistence = CatalogPersistence(),
        licenseStorage: any LicenseStorage = InMemoryLicenseStorage(),
        homebrewCaskMetadataCache: HomebrewCaskMetadataCache = .shared,
        setappCatalogMetadataCache: SetappCatalogMetadataCache = .shared,
        targetLanguageProvider: @escaping @Sendable () -> String = {
            AppLanguageChoice.current.resolvedLanguage()
        }
    ) -> CatalogStore {
        CatalogStore(
            persistence: persistence,
            licenseStorage: licenseStorage,
            homebrewCaskMetadataCache: homebrewCaskMetadataCache,
            setappCatalogMetadataCache: setappCatalogMetadataCache,
            targetLanguageProvider: targetLanguageProvider
        )
    }
}
