import Foundation
import Testing
@testable import AppAtlas

extension CatalogManagementTests {
    @Test @MainActor
    func fastScanAddsConservativeKnownLocalLinks() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )

        store.mergeScannedApps([
            AppEntry(
                name: "Affinity",
                category: "Grafik",
                subcategory: "",
                files: [
                    LocalAppFile(
                        fileName: "Affinity.dmg",
                        fileType: "dmg",
                        sourceCategory: "Grafik",
                        sourceSubcategory: "",
                        relativePath: "Grafik/Affinity.dmg",
                        sizeInBytes: 0,
                        modifiedAt: nil,
                        detectedVersion: nil
                    )
                ]
            )
        ])

        let result = try #require(store.apps.first)
        #expect(result.homepage == URL(string: "https://affinity.serif.com/"))
        #expect(result.downloadURL == URL(string: "https://affinity.serif.com/"))
        #expect(result.metadataSources?.contains("Lokaler Hersteller-Hinweis") == true)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func fastScanAddsKnownLinksForCommonApps() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )

        store.mergeScannedApps([
            knownScannedApp(
                name: "Adobe Photoshop",
                fileName: "Adobe Photoshop v27.1.0 AIO.pkg",
                category: "Grafik",
                subcategory: "Adobe"
            ),
            knownScannedApp(
                name: "Pearcleaner",
                fileName: "Pearcleaner.dmg",
                category: "System",
                subcategory: ""
            ),
            knownScannedApp(
                name: "VLC",
                fileName: "VLC.app",
                category: "Multimedia",
                subcategory: "Video"
            ),
            knownScannedApp(
                name: "Downie 4",
                fileName: "Downie_4.9.11.dmg",
                category: "Internet",
                subcategory: "Downloads"
            ),
            knownScannedApp(
                name: "AnyDesk macOS",
                fileName: "AnyDesk_macOS.dmg",
                category: "Netzwerk",
                subcategory: "Fernwartung"
            )
        ])

        let apps = Dictionary(uniqueKeysWithValues: store.apps.map {
            ($0.name, $0)
        })
        #expect(
            apps["Adobe Photoshop"]?.homepage
                == URL(string: "https://www.adobe.com/products/photoshop.html")
        )
        #expect(
            apps["Pearcleaner"]?.githubURL
                == URL(string: "https://github.com/alienator88/Pearcleaner")
        )
        #expect(
            apps["VLC"]?.downloadURL
                == URL(string: "https://www.videolan.org/vlc/download-macosx.html")
        )
        #expect(
            apps["Downie 4"]?.homepage
                == URL(string: "https://software.charliemonroe.net/downie/")
        )
        #expect(
            apps["AnyDesk macOS"]?.downloadURL
                == URL(string: "https://anydesk.com/downloads/mac-os")
        )
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func fastScanUsesCachedHomebrewCaskMetadata() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let catalogURL = directory.appendingPathComponent("catalog.json")
        let caskURL = directory.appendingPathComponent("homebrew-cask.json")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try Data(
            """
            [
              {
                "token": "kaset",
                "full_token": "kaset",
                "name": ["Kaset"],
                "desc": "Audio cassette player for macOS.",
                "homepage": "https://example.com/kaset",
                "url": "https://example.com/kaset.dmg"
              }
            ]
            """.utf8
        ).write(to: caskURL)
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: catalogURL),
            homebrewCaskMetadataCache: HomebrewCaskMetadataCache(
                fileURL: caskURL
            ),
            targetLanguageProvider: { "de" }
        )

        store.mergeScannedApps([
            knownScannedApp(
                name: "kaset",
                fileName: "kaset-v0.9.0.dmg",
                category: "Multimedia",
                subcategory: "Audio"
            )
        ])

        let app = try #require(store.apps.first)
        #expect(app.homepage == URL(string: "https://example.com/kaset"))
        #expect(app.downloadURL == URL(string: "https://example.com/kaset.dmg"))
        let suggestion = try #require(app.suggestions.first)
        #expect(suggestion.value == "Audio cassette player for macOS.")
        #expect(!suggestion.needsTranslation)
        #expect(store.pendingTranslation == nil)
        #expect(app.metadataSources?.contains("Homebrew-Cask-Katalog") == true)
        try? FileManager.default.removeItem(at: directory)
    }

    @Test @MainActor
    func fastScanUsesCachedSetappCatalogMetadata() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let catalogURL = directory.appendingPathComponent("catalog.json")
        let setappURL = directory.appendingPathComponent("setapp-catalog.json")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try Data(
            """
            {"entries":[
              {
                "name":"Setapp Demo",
                "description":"A sample app from the Setapp catalog.",
                "platform":"mac",
                "platforms":["mac"],
                "slug":"setapp-demo"
              }
            ]}
            """.utf8
        ).write(to: setappURL)
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: catalogURL),
            setappCatalogMetadataCache: SetappCatalogMetadataCache(
                fileURL: setappURL
            ),
            targetLanguageProvider: { "de" }
        )

        store.mergeScannedApps([
            knownScannedApp(
                name: "Setapp Demo",
                fileName: "Setapp-Demo-1.0.dmg",
                category: "Productivity",
                subcategory: "Screenshots"
            )
        ])

        let app = try #require(store.apps.first)
        #expect(
            app.downloadURL == URL(string: "https://setapp.com/apps/setapp-demo")
        )
        #expect(
            app.suggestions.first?.value == "A sample app from the Setapp catalog."
        )
        #expect(app.metadataSources?.contains("Setapp-Katalog") == true)
        try? FileManager.default.removeItem(at: directory)
    }

    @Test
    func setappCatalogParserReadsPublicMacAppEntries() throws {
        let html = """
        <script>self.__next_f.push([1,"6:{\\"applications\\":[{\\"name\\":\\"CleanShot X\\",\\"description\\":\\"Capture screenshots\\",\\"platform\\":\\"mac\\",\\"platforms\\":[\\"mac\\"],\\"slug\\":\\"cleanshot-x\\"},{\\"name\\":\\"Web Tool\\",\\"description\\":\\"Browser only\\",\\"platform\\":\\"web\\",\\"platforms\\":[\\"web\\"],\\"slug\\":\\"web-tool\\"}],\\"pagination\\":{}}"]) </script>
        """

        let catalog = try SetappCatalogMetadataCache.parseCatalog(from: html)

        #expect(catalog.entries.count == 2)
        #expect(catalog.entries.first?.catalogURL == URL(string: "https://setapp.com/apps/cleanshot-x"))
        #expect(catalog.entries.first?.isMacApp == true)
        #expect(catalog.entries.last?.isMacApp == false)
    }

    @Test
    func homebrewCaskLookupHandlesVersionedLocalFileNames() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let caskURL = directory.appendingPathComponent("homebrew-cask.json")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try Data(
            """
            [
              {
                "token": "iina",
                "full_token": "iina",
                "name": ["IINA"],
                "desc": "Modern media player.",
                "homepage": "https://iina.io/",
                "url": "https://dl.iina.io/IINA.v1.4.3.dmg"
              },
              {
                "token": "mos",
                "full_token": "mos",
                "name": ["Mos"],
                "desc": "Mouse scrolling utility.",
                "homepage": "https://mos.caldis.me/",
                "url": "https://github.com/Caldis/Mos/releases/latest"
              },
              {
                "token": "latest",
                "full_token": "latest",
                "name": ["Latest"],
                "desc": "App update tracker.",
                "homepage": "https://max.codes/latest",
                "url": "https://max.codes/latest/0.11.zip"
              },
              {
                "token": "exampletool",
                "full_token": "exampletool",
                "name": ["ExampleTool"],
                "desc": "Example utility.",
                "homepage": "https://example.com/exampletool",
                "url": "https://example.com/exampletool.dmg"
              },
              {
                "token": "example-browser",
                "full_token": "example-browser",
                "name": ["Example Browser"],
                "desc": "Example browser.",
                "homepage": "https://example.com/browser",
                "url": "https://example.com/browser.dmg"
              },
              {
                "token": "example-options+",
                "full_token": "example-options+",
                "name": ["Example Options+"],
                "desc": "Example device settings.",
                "homepage": "https://example.com/options",
                "url": "https://example.com/options.dmg"
              }
            ]
            """.utf8
        ).write(to: caskURL)
        let cache = HomebrewCaskMetadataCache(fileURL: caskURL)

        let iina = AppEntry(
            name: "IINA.v",
            category: "Multimedia",
            subcategory: "",
            files: [
                localFile(
                    named: "IINA.v1.4.2-build164.dmg",
                    category: "Multimedia"
                )
            ]
        )
        let mos = AppEntry(
            name: "Mos.Versions",
            category: "Hardware",
            subcategory: "Mouse",
            files: [
                localFile(
                    named: "Mos.Versions.4.2.0-20260505.1.zip",
                    category: "Hardware",
                    subcategory: "Mouse"
                )
            ]
        )
        let latest = AppEntry(
            name: "",
            category: "System",
            subcategory: "Updates",
            files: [
                localFile(
                    named: "Latest.zip",
                    category: "System",
                    subcategory: "Updates"
                )
            ]
        )
        let numberedTool = AppEntry(
            name: "ExampleTool2",
            category: "Download",
            subcategory: "",
            files: [
                localFile(
                    named: "ExampleTool2.app",
                    category: "Download"
                )
            ]
        )
        let installer = AppEntry(
            name: "ExampleBrowserInstaller",
            category: "Browser",
            subcategory: "",
            files: [
                localFile(
                    named: "ExampleBrowserInstaller.dmg",
                    category: "Browser"
                )
            ]
        )
        let plusEdition = AppEntry(
            name: "exampleoptionsplus",
            category: "Hardware",
            subcategory: "",
            files: [
                localFile(
                    named: "exampleoptionsplus_installer.app",
                    category: "Hardware"
                )
            ]
        )

        #expect(cache.metadata(for: iina)?.homepage == URL(string: "https://iina.io/"))
        #expect(cache.metadata(for: mos)?.homepage == URL(string: "https://mos.caldis.me/"))
        #expect(cache.metadata(for: latest)?.homepage == URL(string: "https://max.codes/latest"))
        #expect(cache.metadata(for: numberedTool)?.homepage == URL(string: "https://example.com/exampletool"))
        #expect(cache.metadata(for: installer)?.homepage == URL(string: "https://example.com/browser"))
        #expect(cache.metadata(for: plusEdition)?.homepage == URL(string: "https://example.com/options"))
        try? FileManager.default.removeItem(at: directory)
    }

    @Test @MainActor
    func cachedHomebrewLookupStaysFastForLargeCatalogs() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let caskURL = directory.appendingPathComponent("homebrew-cask.json")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let casks = (0..<5_000).map {
            """
              {
                "token": "tool-\($0)",
                "full_token": "tool-\($0)",
                "name": ["Tool \($0)"],
                "desc": "Utility app \($0)",
                "homepage": "https://example.com/tool-\($0)",
                "url": "https://example.com/tool-\($0).dmg"
              }
            """
        }.joined(separator: ",\n")
        try Data("[\(casks)]".utf8).write(to: caskURL)
        let cache = HomebrewCaskMetadataCache(fileURL: caskURL)
        let apps = (0..<400).map {
            AppEntry(
                name: "Tool \($0)",
                category: "Tools",
                subcategory: "",
                files: [
                    localFile(
                        named: "tool-\($0).dmg",
                        category: "Tools"
                    )
                ]
            )
        }
        let startedAt = ContinuousClock.now
        let matches = apps.compactMap { cache.metadata(for: $0) }
        let duration = startedAt.duration(to: .now)

        #expect(matches.count == apps.count)
        #expect(duration < .seconds(5))
        try? FileManager.default.removeItem(at: directory)
    }

    @Test @MainActor
    func fastScanReusesConfirmedLocalLinks() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let confirmedStore = ConfirmedMetadataMatchStore(defaults: defaults)
        confirmedStore.confirm(
            appName: "Example Tool",
            url: try #require(URL(string: "https://example.com/tool"))
        )
        let urls = confirmedStore.confirmedURLs(for: "Example Tool")

        #expect(urls == [URL(string: "https://example.com/tool")])
        #expect(confirmedStore.confirmedURLs(
            matchingHomepage: try #require(URL(string: "https://example.com/"))
        ) == [URL(string: "https://example.com/tool")])
        confirmedStore.confirm(
            appName: "Rejected Tool",
            url: try #require(URL(string: "https://example.com/rejected-icon.png"))
        )
        confirmedStore.reject(
            appName: "Rejected Tool",
            url: try #require(URL(string: "https://example.com/rejected-icon.png"))
        )
        #expect(!confirmedStore.confirmedURLs(
            matchingHomepage: try #require(URL(string: "https://example.com"))
        ).contains(try #require(URL(string: "https://example.com/rejected-icon.png"))))
    }

    @Test
    func scannerNameCleanupRemovesLeadingNumbersAndInstallerSuffixes() {
        #expect(
            AppNameNormalizer.displayName(for: "02 RapidRAW.dmg")
                == "RapidRAW"
        )
        #expect(
            AppNameNormalizer.displayName(for: "kaset-v0.9.0.dmg")
                == "kaset"
        )
        #expect(
            AppNameNormalizer.displayName(
                for: "Adobe Photoshop v27.1.0 AIO.pkg"
            ) == "Adobe Photoshop"
        )
        #expect(AppNameNormalizer.displayName(for: "IINA.v") == "IINA")
        #expect(
            AppNameNormalizer.displayName(for: "Mos.Versions") == "Mos"
        )
        #expect(
            AppNameNormalizer.displayName(for: "Lap_0.2.0_aarch64.dmg")
                == "Lap"
        )
        #expect(
            AppNameNormalizer.displayName(
                for: "peazip-10.9.0.DARWIN.aarch64.dmg"
            ) == "peazip"
        )
        #expect(
            AppNameNormalizer.displayName(for: "Example_arm64.zip")
                == "Example"
        )
        #expect(
            AppNameNormalizer.displayName(for: "Example_x86_64.zip")
                == "Example"
        )
    }

    @Test
    func catalogEntryFilterDropsTechnicalInstallerHelpers() {
        let filter = CatalogEntryFilter()
        #expect(!filter.shouldInclude(localFile(named: "Activation.pkg")))
        #expect(!filter.shouldInclude(localFile(named: "Adobe Runtime UB.pkg")))
        #expect(!filter.shouldInclude(localFile(named: "CCXP.pkg")))
        #expect(!filter.shouldInclude(localFile(named: "Adobe Creative Cloud Cleaner Tool.app")))
        #expect(filter.shouldInclude(localFile(named: "Adobe Photoshop.pkg")))
    }
}
