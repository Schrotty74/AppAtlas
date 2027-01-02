import Foundation
import Testing
@testable import AppAtlas

extension CatalogManagementTests {
    @Test
    func appleLookupRecognizesExactBundleIdentifiers() {
        #expect(
            AppleArtworkLookup.isExactBundleIdentifierMatch(
                localBundleIdentifiers: ["com.example.Product"],
                candidateBundleIdentifier: "com.example.product"
            )
        )
        #expect(
            !AppleArtworkLookup.isExactBundleIdentifierMatch(
                localBundleIdentifiers: ["com.example.Product"],
                candidateBundleIdentifier: "com.example.Other"
            )
        )
    }

    @Test
    func detectsEquivalentLinksWithoutQueryOrTrailingSlash() throws {
        let first = try #require(
            URL(string: "https://example.com/download/?source=test")
        )
        let second = try #require(
            URL(string: "https://example.com/download")
        )
        let other = try #require(
            URL(string: "https://example.com/project")
        )

        #expect(URLRedirectResolver.equivalent(first, second))
        #expect(!URLRedirectResolver.equivalent(first, other))
    }

    @Test
    func nameMatcherHandlesVersionedAndSuffixedNames() {
        #expect(AppNameMatcher.similarity("Example", "Example 8") == 1)
        #expect(AppNameMatcher.similarity("Example Pro", "Example") < 0.8)
        #expect(AppNameMatcher.similarity("Tool: Mac Edition", "Tool") == 1)
        #expect(AppNameMatcher.searchName("Example darwin") == "Example")
        #expect(AppNameMatcher.similarity("Example darwin", "example") == 1)
        #expect(AppNameMatcher.similarity("Example", "Example Track") < 0.8)
        #expect(AppNameMatcher.searchName("Example Apple Silicon") == "Example")
        #expect(AppNameMatcher.similarity("Unrelated", "Example") < 0.8)
    }

    @Test
    func metadataScorerKeepsProductEditionsSeparate() {
        let app = AppEntry(
            name: "Example Pro",
            category: "Grafik",
            subcategory: "",
            files: []
        )
        let genericCandidate = MetadataMatchCandidate(
            name: "Example",
            contextText: "Professional graphics editor",
            developer: nil,
            url: nil,
            bundleIdentifier: nil,
            sourceReliability: 0.95
        )

        #expect(
            MetadataMatchScorer.score(app: app, candidate: genericCandidate) == 0
        )
    }

    @Test
    func githubPageFallbackPrefersMatchingExternalHomepage() {
        let html = """
        <a href="https://unrelated.example/project">Other</a>
        <a href="https://project.example/docs/intro">Project docs</a>
        """

        #expect(
            GitHubRepositoryLookup.externalHomepage(
                in: html,
                repositoryName: "project"
            ) == URL(string: "https://project.example")
        )
    }

    @Test
    func categoryContextRejectsTechnicalLibraryForGraphics() {
        #expect(
            !AppContextMatcher.isPlausible(
                category: "Grafik",
                subcategory: "",
                candidateText: "Java concurrency library for CPU scheduling"
            )
        )
        #expect(
            AppContextMatcher.isPlausible(
                category: "Grafik",
                subcategory: "",
                candidateText: "Professional graphics and creative design suite"
            )
        )
        #expect(
            AppContextMatcher.searchHint(
                category: "Grafik",
                subcategory: ""
            ) == "graphics design"
        )
    }

    @Test
    func metadataScorerRequiresConfidenceAndClearWinner() throws {
        let app = AppEntry(
            name: "Canvas",
            category: "Grafik",
            subcategory: "Bildbearbeitung",
            files: []
        )
        let strong = MetadataMatchCandidate(
            name: "Canvas",
            contextText: "Professional graphics image editor and design app",
            developer: nil,
            url: URL(string: "https://canvas.example"),
            bundleIdentifier: nil,
            sourceReliability: 0.95
        )
        let weak = MetadataMatchCandidate(
            name: "Canvas Thread",
            contextText: "Java concurrency developer library",
            developer: nil,
            url: URL(string: "https://code.example"),
            bundleIdentifier: nil,
            sourceReliability: 0.6
        )
        let clearResult = try #require(
            MetadataMatchScorer.result(
                app: app,
                ranked: MetadataMatchScorer.ranked(
                    app: app,
                    candidates: [strong, weak],
                    candidate: { $0 }
                )
            )
        )
        let ambiguousResult = try #require(
            MetadataMatchScorer.result(
                app: app,
                ranked: MetadataMatchScorer.ranked(
                    app: app,
                    candidates: [strong, strong],
                    candidate: { $0 }
                )
            )
        )

        #expect(clearResult.match.decision == .automatic)
        #expect(
            clearResult.match.margin
                >= MetadataMatchScorer.minimumAutomaticMargin
        )
        #expect(ambiguousResult.match.decision == .review)
        #expect(ambiguousResult.match.margin == 0)
    }

    @Test
    func metadataScorerRejectsDifferentProductEditions() {
        #expect(
            AppNameNormalizer.displayName(
                for: "Adobe Photoshop v27.1.0 AIO.pkg"
            ) == "Adobe Photoshop"
        )

        let app = AppEntry(
            name: "Adobe Photoshop",
            category: "Grafik",
            subcategory: "Adobe",
            files: [
                LocalAppFile(
                    fileName: "Adobe Photoshop v27.1.0 AIO.pkg",
                    fileType: "pkg",
                    sourceCategory: "Grafik",
                    sourceSubcategory: "Adobe",
                    relativePath: "Grafik/Adobe/Adobe Photoshop v27.1.0 AIO.pkg",
                    sizeInBytes: 0,
                    modifiedAt: nil,
                    detectedVersion: "27.1.0"
                )
            ]
        )
        let elements = MetadataMatchCandidate(
            name: "Adobe Photoshop Elements 2026",
            contextText: "Adobe photo editor",
            developer: "Adobe",
            url: URL(string: "https://www.adobe.com/products/photoshop-elements.html"),
            bundleIdentifier: nil,
            sourceReliability: 0.95
        )
        let photoshop = MetadataMatchCandidate(
            name: "Adobe Photoshop",
            contextText: "Adobe photo editor",
            developer: "Adobe",
            url: URL(string: "https://www.adobe.com/products/photoshop.html"),
            bundleIdentifier: nil,
            sourceReliability: 0.95
        )

        #expect(MetadataMatchScorer.score(app: app, candidate: elements) == 0)
        #expect(
            MetadataMatchScorer.hasConflictingProductQualifier(
                appName: "Adobe Photoshop",
                candidateURL: URL(
                    string: "https://www.adobe.com/products/photoshop-elements/whats-new.html"
                )
            )
        )
        #expect(
            !MetadataMatchScorer.hasConflictingProductQualifier(
                appName: "Adobe Photoshop",
                candidateURL: URL(
                    string: "https://www.adobe.com/products/photoshop.html"
                )
            )
        )
        #expect(
            MetadataMatchScorer.score(app: app, candidate: photoshop)
                > MetadataMatchScorer.automaticThreshold
        )
    }

    @Test
    func metadataScorerUsesBundleIdentifierAndCategoryContext() {
        let file = LocalAppFile(
            fileName: "Affinity.app",
            fileType: "app",
            sourceCategory: "Grafik",
            sourceSubcategory: "Bildbearbeitung",
            relativePath: "Grafik/Affinity.app",
            sizeInBytes: 0,
            modifiedAt: nil,
            detectedVersion: nil,
            bundleIdentifier: "com.example.affinity"
        )
        let app = AppEntry(
            name: "Affinity",
            category: "Grafik",
            subcategory: "Bildbearbeitung",
            files: [file]
        )
        let correct = MetadataMatchScorer.score(
            app: app,
            candidate: MetadataMatchCandidate(
                name: "Affinity",
                contextText: "Graphics photo image editor",
                developer: nil,
                url: nil,
                bundleIdentifier: "com.example.affinity",
                sourceReliability: 0.95
            )
        )
        let technical = MetadataMatchScorer.score(
            app: app,
            candidate: MetadataMatchCandidate(
                name: "Thread Affinity",
                contextText: "Java CPU concurrency developer library",
                developer: nil,
                url: nil,
                bundleIdentifier: "org.example.thread-affinity",
                sourceReliability: 0.7
            )
        )

        #expect(correct >= MetadataMatchScorer.automaticThreshold)
        #expect(technical < MetadataMatchScorer.reviewThreshold)
    }

    @Test
    func metadataScorerUsesBundleIdentifierToBreakCloseTies() throws {
        let app = AppEntry(
            name: "AppCleaner",
            category: "System",
            subcategory: "Cleaner",
            files: [
                LocalAppFile(
                    fileName: "AppCleaner.app",
                    fileType: "app",
                    sourceCategory: "System",
                    sourceSubcategory: "Cleaner",
                    relativePath: "System/Cleaner/AppCleaner.app",
                    sizeInBytes: 0,
                    modifiedAt: nil,
                    detectedVersion: nil,
                    bundleIdentifier: "net.freemacsoft.AppCleaner"
                )
            ]
        )
        let wrong = MetadataMatchCandidate(
            name: "AppCleaner",
            contextText: "Cleaner utility",
            developer: nil,
            url: nil,
            bundleIdentifier: "com.example.AppCleaner",
            sourceReliability: 0.95
        )
        let correct = MetadataMatchCandidate(
            name: "AppCleaner",
            contextText: "Cleaner utility",
            developer: nil,
            url: nil,
            bundleIdentifier: "net.freemacsoft.AppCleaner",
            sourceReliability: 0.95
        )

        let selection = try #require(
            MetadataMatchScorer.result(
                app: app,
                ranked: MetadataMatchScorer.ranked(
                    app: app,
                    candidates: [wrong, correct],
                    candidate: { $0 }
                )
            )
        )

        #expect(selection.candidate.bundleIdentifier == correct.bundleIdentifier)
        #expect(selection.match.decision == .automatic)
        #expect(
            selection.match.margin
                >= MetadataMatchScorer.minimumAutomaticMargin
        )
    }

    @Test
    func metadataScorerUsesConfiguredReviewThresholds() {
        #expect(MetadataMatchScorer.automaticThreshold == 0.80)
        #expect(MetadataMatchScorer.reviewThreshold == 0.65)
        #expect(MetadataMatchScorer.minimumAutomaticMargin == 0.08)
    }

    @Test @MainActor
    func websiteReviewListOnlyShowsUnresolvedLookupMisses() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        store.add([
            AppEntry(
                name: "Only Missing Homepage",
                category: "Test",
                subcategory: "",
                files: []
            ),
            AppEntry(
                name: "Failed Lookup",
                category: "Test",
                subcategory: "",
                files: [],
                onlineLookupStatus: .failed
            ),
            AppEntry(
                name: "Suppressed Failed Lookup",
                category: "Test",
                subcategory: "",
                files: [],
                websitePromptSuppressed: true,
                onlineLookupStatus: .failed
            ),
            AppEntry(
                name: "Found Homepage",
                category: "Test",
                subcategory: "",
                homepage: URL(string: "https://example.com"),
                files: [],
                onlineLookupStatus: .failed
            )
        ])

        #expect(store.appsNeedingWebsiteReview.map(\.name) == ["Failed Lookup"])
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test
    func confirmedMetadataMatchesRemainLocalAndReusable() throws {
        let suiteName = "AppAtlasTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }
        let store = ConfirmedMetadataMatchStore(defaults: defaults)
        let url = try #require(
            URL(string: "https://developer.example/app")
        )

        store.confirm(appName: "Example", url: url)
        store.confirm(appName: "Example", appleTrackID: 42)
        store.confirm(
            appName: "Example",
            suggestionKind: CatalogSuggestionKind.description.rawValue,
            value: "Eine bestätigte Beschreibung."
        )

        #expect(store.domainScore(
            for: "Example",
            candidateURL: url
        ) == 1)
        #expect(store.isConfirmed(appName: "Example", appleTrackID: 42))
        #expect(store.isConfirmed(appName: "Other Example", url: url))
        #expect(store.isConfirmed(
            appName: "Example",
            suggestionKind: CatalogSuggestionKind.description.rawValue,
            value: "Eine bestätigte Beschreibung."
        ))
        #expect(store.domainScore(
            for: "Other Example",
            candidateURL: url
        ) == 1)

        store.reject(appName: "Rejected Example", url: url)
        store.reject(appName: "Rejected Example", appleTrackID: 99)
        store.reject(
            appName: "Rejected Example",
            suggestionKind: CatalogSuggestionKind.description.rawValue,
            value: "Eine abgelehnte Beschreibung."
        )
        let reloadedStore = ConfirmedMetadataMatchStore(defaults: defaults)

        #expect(reloadedStore.isRejected(
            appName: "Rejected Example",
            url: url
        ))
        #expect(reloadedStore.isRejected(
            appName: "Other Example",
            url: url
        ))
        #expect(reloadedStore.isRejected(
            appName: "Rejected Example",
            appleTrackID: 99
        ))
        #expect(reloadedStore.isRejected(
            appName: "Rejected Example",
            suggestionKind: CatalogSuggestionKind.description.rawValue,
            value: "Eine abgelehnte Beschreibung."
        ))
        #expect(reloadedStore.domainScore(
            for: "Rejected Example",
            candidateURL: url
        ) == 0)
    }

    @Test @MainActor
    func websitePromptExclusionPersistsAndCanBeReenabled() async throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let persistence = CatalogPersistence(fileURL: fileURL)
        let store = makeCatalogStore(persistence: persistence)
        let app = AppEntry(
            name: "No Website Prompt",
            category: "System",
            subcategory: "Tools",
            files: [],
            sourceStatus: .manual
        )
        store.add(app)

        store.suppressWebsitePrompt(for: app.id)

        #expect(store.websitePromptExclusions.map(\.id) == [app.id])
        #expect(store.apps.first?.suppressesWebsitePrompt == true)

        let reloaded = makeCatalogStore(persistence: persistence)
        await reloaded.loadBundledCatalog()
        #expect(reloaded.websitePromptExclusions.map(\.id) == [app.id])
        #expect(reloaded.pendingWebsitePrompt == nil)

        reloaded.allowWebsitePrompt(for: app.id)
        #expect(reloaded.websitePromptExclusions.isEmpty)
        #expect(reloaded.apps.first?.suppressesWebsitePrompt == false)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func confirmingWebsiteClearsPromptExclusion() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let app = AppEntry(
            name: "Website Test",
            category: "System",
            subcategory: "Tools",
            files: [],
            websitePromptSuppressed: true
        )
        store.add(app)

        store.confirmWebsite("https://example.com", for: app.id)

        #expect(store.apps.first?.homepage == URL(string: "https://example.com"))
        #expect(store.websitePromptExclusions.isEmpty)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func confirmedWebsiteDerivesGitHubAndDownloadLinks() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let githubApp = AppEntry(
            name: "Pearcleaner",
            category: "System",
            subcategory: "Cleaner",
            files: []
        )
        let installerApp = AppEntry(
            name: "Direct Installer",
            category: "System",
            subcategory: "Tools",
            files: []
        )
        store.add([githubApp, installerApp])

        store.confirmWebsite(
            "https://github.com/alienator88/Pearcleaner/releases/latest",
            for: githubApp.id
        )
        store.confirmWebsite(
            "https://downloads.example.com/DirectInstaller.dmg",
            for: installerApp.id
        )

        let apps = Dictionary(uniqueKeysWithValues: store.apps.map {
            ($0.name, $0)
        })
        #expect(
            apps["Pearcleaner"]?.homepage
                == URL(string: "https://github.com/alienator88/Pearcleaner")
        )
        #expect(
            apps["Pearcleaner"]?.githubURL
                == URL(string: "https://github.com/alienator88/Pearcleaner")
        )
        #expect(
            apps["Pearcleaner"]?.downloadURL
                == URL(string: "https://github.com/alienator88/Pearcleaner/releases/latest")
        )
        #expect(
            apps["Direct Installer"]?.homepage
                == URL(string: "https://downloads.example.com")
        )
        #expect(
            apps["Direct Installer"]?.downloadURL
                == URL(string: "https://downloads.example.com/DirectInstaller.dmg")
        )
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }
}
