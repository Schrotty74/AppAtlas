import Foundation
import Testing
@testable import AppAtlas

extension CatalogManagementTests {
    @Test @MainActor
    func loadedDescriptionsTranslateOnlyAfterExplicitRefresh() async throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let persistence = CatalogPersistence(fileURL: fileURL)
        try persistence.save([
            AppEntry(
                name: "Example",
                summary: "A useful utility",
                details: "This application manages files and improves daily workflows on the Mac.",
                category: "System",
                subcategory: "Tools",
                files: [],
                sourceStatus: .manual,
                userCustomizations: UserCustomizations()
            )
        ])
        let store = makeCatalogStore(
            persistence: persistence,
            targetLanguageProvider: { "de" }
        )

        await store.loadBundledCatalog()

        #expect(store.pendingTranslation == nil)

        store.refreshDescriptionTranslations()

        let refreshedApp = try #require(store.apps.first)
        #expect(refreshedApp.suggestions.isEmpty)
        #expect(store.pendingTranslation == nil)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func englishModeKeepsEnglishAndTranslatesOtherLanguagesToEnglish() async throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let persistence = CatalogPersistence(fileURL: fileURL)
        try persistence.save([
            AppEntry(
                name: "English",
                details: "This application manages files and improves workflows.",
                category: "System",
                subcategory: "Tools",
                files: [],
                sourceStatus: .manual
            ),
            AppEntry(
                name: "German",
                details: "Diese Anwendung verwaltet Dateien und verbessert Arbeitsabläufe.",
                category: "System",
                subcategory: "Werkzeuge",
                files: [],
                sourceStatus: .manual
            )
        ])
        let store = makeCatalogStore(
            persistence: persistence,
            targetLanguageProvider: { "en" }
        )

        await store.loadBundledCatalog()

        #expect(store.pendingTranslation == nil)

        store.refreshDescriptionTranslations()

        let refreshedEnglish = try #require(
            store.apps.first { $0.name == "English" }
        )
        let refreshedGerman = try #require(
            store.apps.first { $0.name == "German" }
        )
        #expect(!refreshedEnglish.suggestions.contains { $0.kind == .description })
        #expect(!refreshedGerman.suggestions.contains { $0.kind == .description })
        #expect(store.pendingTranslation == nil)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func keepsManualMetadataEdits() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(persistence: CatalogPersistence(fileURL: fileURL))
        var app = AppMetadataEnricher().enrich(
            AppEntry(
                name: "Example Browser",
                category: "Browser",
                subcategory: "",
                files: []
            )
        )
        store.add(app)

        app.details = "Meine eigene Beschreibung"
        app.homepage = URL(string: "https://example.com")
        store.update(app)

        #expect(store.apps.first?.details == "Meine eigene Beschreibung")
        #expect(store.apps.first?.homepage?.host() == "example.com")
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func addsMissingDescriptionEvenWhenIconAlreadyExists() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let icon = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        ))
        let description = "Eine konkrete Beschreibung \(UUID().uuidString)."
        let app = AppEntry(
            name: "Metadata Test",
            details: "Metadata Test ist eine Anwendung aus dem Bereich Test. Beschreibung und offizielle Links können lokal ergänzt oder online verifiziert werden.",
            category: "Test",
            subcategory: "",
            iconData: icon,
            files: []
        )
        store.add(app)

        store.applyOnlineMetadata(
            AppleArtworkLookup.Metadata(
                description: description,
                homepage: nil,
                downloadURL: nil,
                artworkURL: nil
            ),
            iconData: nil,
            to: app.id
        )

        #expect(store.apps.first?.hasIcon == true)
        #expect(store.pendingTranslation == nil)
        let suggestion = try #require(store.apps.first?.suggestions.first)
        store.acceptSuggestion(suggestion.id, for: app.id)
        #expect(store.apps.first?.details == description)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func automaticForeignDescriptionStartsTranslationDownload() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL),
            targetLanguageProvider: { "de" }
        )
        let app = AppEntry(
            name: "Metadata Test",
            details: "Metadata Test ist eine Anwendung aus dem Bereich Test. Beschreibung und offizielle Links können lokal ergänzt oder online verifiziert werden.",
            category: "Test",
            subcategory: "",
            files: []
        )
        store.add(app)

        store.applyOnlineMetadata(
            AppleArtworkLookup.Metadata(
                description: "A focused app for managing audio recordings.",
                homepage: nil,
                downloadURL: nil,
                artworkURL: nil
            ),
            iconData: nil,
            to: app.id
        )

        let suggestion = try #require(store.apps.first?.suggestions.first)
        #expect(suggestion.kind == .description)
        #expect(suggestion.needsTranslation == false)
        #expect(store.pendingTranslation == nil)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func acceptedDescriptionSuggestionDoesNotReappearAfterRefresh() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL),
            targetLanguageProvider: { "de" }
        )
        let description = "Akzeptierte Beschreibung \(UUID().uuidString)."
        let app = AppEntry(
            name: "Accepted Description Test \(UUID().uuidString)",
            details: "Beschreibung und offizielle Links können lokal ergänzt oder online verifiziert werden.",
            category: "Test",
            subcategory: "",
            files: []
        )
        store.add(app)

        store.applyOnlineMetadata(
            AppleArtworkLookup.Metadata(
                description: description,
                homepage: nil,
                downloadURL: nil,
                artworkURL: nil
            ),
            iconData: nil,
            to: app.id
        )
        let suggestion = try #require(store.apps.first?.suggestions.first)
        store.acceptSuggestion(suggestion.id, for: app.id)

        #expect(store.apps.first?.suggestions.isEmpty == true)

        store.applyOnlineMetadata(
            AppleArtworkLookup.Metadata(
                description: description,
                homepage: nil,
                downloadURL: nil,
                artworkURL: nil
            ),
            iconData: nil,
            to: app.id
        )

        #expect(store.apps.first?.suggestions.isEmpty == true)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func rejectedDescriptionSuggestionDoesNotReappearAfterRefresh() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL),
            targetLanguageProvider: { "de" }
        )
        let description = "Abgelehnte Beschreibung \(UUID().uuidString)."
        let app = AppEntry(
            name: "Rejected Description Test \(UUID().uuidString)",
            details: "Beschreibung und offizielle Links können lokal ergänzt oder online verifiziert werden.",
            category: "Test",
            subcategory: "",
            files: []
        )
        store.add(app)

        store.applyOnlineMetadata(
            AppleArtworkLookup.Metadata(
                description: description,
                homepage: nil,
                downloadURL: nil,
                artworkURL: nil
            ),
            iconData: nil,
            to: app.id
        )
        let suggestion = try #require(store.apps.first?.suggestions.first)
        store.dismissSuggestion(suggestion.id, for: app.id)

        #expect(store.apps.first?.suggestions.isEmpty == true)

        store.applyOnlineMetadata(
            AppleArtworkLookup.Metadata(
                description: description,
                homepage: nil,
                downloadURL: nil,
                artworkURL: nil
            ),
            iconData: nil,
            to: app.id
        )

        #expect(store.apps.first?.suggestions.isEmpty == true)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test
    func recognizesCurrentGeneratedDescriptionAsPlaceholder() {
        let text = "Example ist eine Anwendung aus dem Bereich Test. Beschreibung und offizielle Links können lokal ergänzt oder online verifiziert werden."

        #expect(AppMetadataEnricher.isPlaceholderDescription(text))
        #expect(
            !AppMetadataEnricher.isPlaceholderDescription(
                "Eine manuell gepflegte Beschreibung."
            )
        )
    }

    @Test
    func expandsShortDescriptionWithUsefulFunctionHints() {
        let expanded = AppMetadataEnricher.expandedDescription(
            sourceText: "A focused image editor.",
            category: "Grafik",
            subcategory: "Bildbearbeitung",
            keywords: ["RAW"]
        )

        #expect(expanded.contains("Typische Funktionen:"))
        #expect(expanded.contains("Bilder anzeigen"))
    }

    @Test
    func detectsDescriptionLanguageAndMarksOriginalFallback() {
        let german = "Diese Anwendung verwaltet Dateien und erleichtert die tägliche Arbeit auf dem Mac."
        let english = "This application manages files and improves daily workflows on the Mac."

        #expect(
            DescriptionLanguageProcessor.isGerman(
                DescriptionLanguageProcessor.detectedLanguage(for: german)
            )
        )
        #expect(
            !DescriptionLanguageProcessor.isGerman(
                DescriptionLanguageProcessor.detectedLanguage(for: english)
            )
        )
        #expect(
            DescriptionLanguageProcessor.originalWithLanguageNote(
                english,
                language: "en"
            ) == english
        )
    }

    @Test @MainActor
    func manualMetadataEditProtectsFieldsAndResolvesReview() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let suggestion = CatalogSuggestion(
            kind: .homepage,
            value: "https://example.com",
            sourceLabel: "Test"
        )
        let app = AppEntry(
            name: "Review Test",
            details: "Unvollständig",
            category: "Test",
            subcategory: "",
            files: [],
            reviewSuggestions: [suggestion]
        )
        store.add(app)
        var edited = try #require(store.apps.first)
        edited.details = "Manuell gepflegte Beschreibung."
        edited.homepage = URL(string: "https://manual.example")
        store.update(edited)

        let result = try #require(store.apps.first)
        #expect(result.customizations.description)
        #expect(result.customizations.links)
        #expect(result.suggestions.isEmpty)
        #expect(result.reviewStatus == .confirmed)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func translatedSuggestionReplacesOriginalDescription() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let suggestion = CatalogSuggestion(
            kind: .description,
            value: "An English app description.",
            sourceLabel: "Test",
            detectedLanguage: "en",
            needsTranslation: true
        )
        let app = AppEntry(
            name: "Translation Test",
            category: "Test",
            subcategory: "",
            files: [],
            reviewSuggestions: [suggestion]
        )
        store.add(app)

        store.acceptSuggestion(suggestion.id, for: app.id)

        let result = try #require(store.apps.first)
        #expect(result.details.contains("An English app description."))
        #expect(result.suggestions.isEmpty)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test @MainActor
    func editorStyleSaveDoesNotTurnAutomaticIconIntoManualIcon() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let app = AppEntry(
            name: "Automatic Icon",
            details: "Original",
            category: "Test",
            subcategory: "",
            iconFileName: "automatic.png",
            files: [],
            userCustomizations: UserCustomizations(),
            iconOrigin: .iTunes
        )
        store.add(app)
        var edited = try #require(store.apps.first)
        edited.details = "Manuell bearbeitete Beschreibung."
        edited.iconData = nil
        edited.iconFileName = "automatic.png"
        edited.iconOrigin = .iTunes

        store.update(edited)

        let result = try #require(store.apps.first)
        #expect(!result.customizations.icon)
        #expect(result.customizations.description)
        #expect(result.iconOrigin == .iTunes)
        try? FileManager.default.removeItem(
            at: fileURL.deletingLastPathComponent()
        )
    }

    @Test
    func enrichesPlaceholderDescriptions() {
        let app = AppEntry(
            name: "Movie Tool",
            summary: "Aus einem lokalen App-Bestand importiert.",
            details: "Metadaten und Beschreibung müssen noch geprüft und ergänzt werden.",
            category: "Multimedia",
            subcategory: "Video",
            files: []
        )

        let enriched = AppMetadataEnricher().enrich(app)

        #expect(enriched.summary.contains("Video"))
        #expect(enriched.details.contains("Multimedia / Video"))
    }
}
