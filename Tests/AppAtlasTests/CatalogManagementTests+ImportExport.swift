import Foundation
import Testing
@testable import AppAtlas

extension CatalogManagementTests {
    @Test
    func importsLicenseManagerJSONAndMatchesOnlyConfidentApps() throws {
        let json = """
        {
          "licenses": [
            {
              "softwareName": "Example Pro",
              "licenseKey": "value-one",
              "licenseKey2": "value-two",
              "licenseType": "Lifetime",
              "userEmail": "user@example.com",
              "notes": "Private note"
            },
            {
              "softwareName": "Unknown Tool",
              "licenseKey": "unknown-value",
              "licenseType": "Lifetime"
            }
          ]
        }
        """
        let importer = LicenseDataImporter()
        let licenses = try importer.decode(
            data: Data(json.utf8),
            fileExtension: "json"
        )
        let app = AppEntry(
            name: "Example",
            category: "Test",
            subcategory: "",
            files: []
        )

        let plan = importer.plan(licenses: licenses, apps: [app])

        #expect(plan.matches.count == 1)
        #expect(plan.matches.first?.appID == app.id)
        #expect(plan.matches.first?.record.serialNumber == "value-one\nvalue-two")
        #expect(plan.unmatchedNames == ["Unknown Tool"])
    }

    @Test
    func licenseImportMatchesPackagingSuffixesAndMergesDuplicates() throws {
        let firstValue = UUID().uuidString
        let secondValue = UUID().uuidString
        let json = """
        {
          "licenses": [
            {
              "softwareName": "Example Tool",
              "licenseKey": "\(firstValue)"
            },
            {
              "softwareName": "Example Tool",
              "licenseKey": "\(secondValue)"
            },
            {
              "softwareName": "Mouse Utility for Mac",
              "licenseKey": "value"
            }
          ]
        }
        """
        let apps = [
            AppEntry(
                name: "Example Tool v2 2 1",
                category: "Test",
                subcategory: "",
                files: []
            ),
            AppEntry(
                name: "MouseUtilityApp",
                category: "Test",
                subcategory: "",
                files: []
            )
        ]
        let importer = LicenseDataImporter()
        let licenses = try importer.decode(
            data: Data(json.utf8),
            fileExtension: "json"
        )

        let plan = importer.plan(licenses: licenses, apps: apps)

        #expect(plan.matches.count == 2)
        #expect(plan.unmatchedNames.isEmpty)
        #expect(plan.ambiguousNames.isEmpty)
        let merged = try #require(
            plan.matches.first { $0.appName == "Example Tool v2 2 1" }
        )
        #expect(merged.record.serialNumber.contains(firstValue))
        #expect(merged.record.serialNumber.contains(secondValue))
    }

    @Test
    func licenseImportKeepsTrulyMissingAppsAvailableForManualCreation() {
        let missing = ImportedLicense(
            softwareName: "Store Only Utility",
            record: AppLicenseRecord(serialNumber: UUID().uuidString)
        )

        let plan = LicenseDataImporter().plan(licenses: [missing], apps: [])

        #expect(plan.matches.isEmpty)
        #expect(plan.unmatchedNames == ["Store Only Utility"])
        #expect(plan.unmatchedLicenses.first?.record.isEmpty == false)
    }

    @Test
    func licenseImportCanCreatePrivateManualCatalogEntries() throws {
        let licenseStorage = InMemoryLicenseStorage()
        let privateValue = UUID().uuidString
        let missing = ImportedLicense(
            softwareName: "Store Only Utility",
            record: AppLicenseRecord(serialNumber: privateValue)
        )
        let plan = LicenseDataImporter().plan(licenses: [missing], apps: [])

        let outcome = LicenseImportService(
            licenseStorage: licenseStorage
        ).apply(
            plan,
            createMissingEntries: true
        )

        let app = try #require(outcome.createdApps.first)
        #expect(app.name == "Store Only Utility")
        #expect(app.category == "Lizenzen")
        #expect(app.files.isEmpty)
        #expect(outcome.saveResult.savedCount == 1)
        #expect(
            licenseStorage.load(for: app.id)?.serialNumber
                == privateValue
        )
    }

    @Test
    func importsLicenseManagerCSVLicenseSection() throws {
        let csv = """
        # CATEGORIES
        # Name,Color,SortOrder
        Utilities,#000000,0

        # LICENSES
        softwareName,licenseKey,licenseKey2,licenseType,userEmail,notes
        "Example, App",value-one,value-two,Lifetime,user@example.com,"Private, note"
        """
        let licenses = try LicenseDataImporter().decode(
            data: Data(csv.utf8),
            fileExtension: "csv"
        )

        #expect(licenses.count == 1)
        #expect(licenses.first?.softwareName == "Example, App")
        #expect(licenses.first?.record.serialNumber == "value-one\nvalue-two")
        #expect(licenses.first?.record.notes == "Private, note")
    }

    @Test
    func licenseImportKeepsExistingValues() {
        let existingValue = UUID().uuidString
        let importedValue = UUID().uuidString
        let existing = AppLicenseRecord(
            serialNumber: existingValue,
            registeredEmail: "",
            licenseType: "Existing",
            notes: ""
        )
        let imported = AppLicenseRecord(
            serialNumber: importedValue,
            registeredEmail: "user@example.com",
            licenseType: "Imported",
            notes: "Imported note"
        )

        let merged = existing.mergingMissingValues(from: imported)

        #expect(merged.serialNumber == existingValue)
        #expect(merged.registeredEmail == "user@example.com")
        #expect(merged.licenseType == "Existing")
        #expect(merged.notes == "Imported note")
    }

    @Test
    func persistsManualApps() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let persistence = CatalogPersistence(fileURL: fileURL)
        let app = AppEntry(
            name: "Test App",
            summary: "Manuell",
            category: "Test",
            subcategory: "Werkzeuge",
            files: [],
            sourceStatus: .manual
        )

        try persistence.save([app])
        let loadedApps = try persistence.load()
        let loaded = try #require(loadedApps)

        #expect(loaded == [app])
        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
    }

    @Test
    func catalogEncodingNeverContainsLicenseSecrets() throws {
        let app = AppEntry(
            name: "Private Test App",
            category: "Test",
            subcategory: "",
            files: []
        )
        let encoded = try JSONEncoder().encode(app)
        let text = try #require(String(data: encoded, encoding: .utf8))

        #expect(!text.localizedCaseInsensitiveContains("serial"))
        #expect(!text.localizedCaseInsensitiveContains("license"))
    }

    @Test
    func storesPrivateLicenseRecord() throws {
        let licenseStorage = InMemoryLicenseStorage()
        let appID = UUID()
        let record = AppLicenseRecord(
            serialNumber: ["TEST", "NOT", "REAL"].joined(separator: "-"),
            registeredEmail: "test@example.invalid",
            licenseType: "Test",
            notes: "Wird nach dem Test gelöscht."
        )
        try licenseStorage.save(record, for: appID)

        #expect(licenseStorage.load(for: appID) == record)
    }

    @Test
    func catalogDocumentRoundTripsWithoutLicenseData() throws {
        let app = AppEntry(
            name: "Example App",
            category: "Example",
            subcategory: "",
            files: []
        )
        let data = try CatalogDocument(apps: [app]).encoded()
        let decoded = try CatalogDocument.decode(data)
        let text = try #require(String(data: data, encoding: .utf8))

        #expect(decoded.apps == [app])
        #expect(!text.localizedCaseInsensitiveContains("serial"))
        #expect(!text.localizedCaseInsensitiveContains("registeredEmail"))
    }

    @Test
    func encryptedCatalogTransferProtectsAndRestoresLicenseData() throws {
        let licenseStorage = InMemoryLicenseStorage()
        let app = AppEntry(
            name: "Transfer Test",
            category: "Test",
            subcategory: "",
            files: []
        )
        let secret = ["PRIVATE", "TEST", "VALUE"].joined(separator: "-")
        let license = AppLicenseRecord(serialNumber: secret)
        try licenseStorage.save(license, for: app.id)

        let data = try CatalogTransferDocument.encoded(
            apps: [app],
            protection: .licensesEncrypted(
                password: "a-long-test-password"
            ),
            licenseStore: licenseStorage
        )
        let text = try #require(String(data: data, encoding: .utf8))
        let decoded = try CatalogTransferDocument.decode(
            data,
            password: "a-long-test-password"
        )

        #expect(CatalogTransferDocument.requiresPassword(data))
        #expect(!text.contains(secret))
        #expect(decoded.apps == [app])
        #expect(decoded.licenses[app.id] == license)
    }

    @Test
    func rejectsWrongCatalogTransferPassword() throws {
        let licenseStorage = InMemoryLicenseStorage()
        let data = try CatalogTransferDocument.encoded(
            apps: [],
            protection: .licensesEncrypted(
                password: "correct-test-password"
            ),
            licenseStore: licenseStorage
        )

        #expect(throws: CatalogTransferError.self) {
            try CatalogTransferDocument.decode(
                data,
                password: "incorrect-test-password"
            )
        }
    }

    @Test
    func plaintextCatalogTransferIncludesChosenLicenseData() throws {
        let licenseStorage = InMemoryLicenseStorage()
        let app = AppEntry(
            name: "Plain Transfer Test",
            category: "Test",
            subcategory: "",
            files: []
        )
        let secret = ["VISIBLE", "TEST", "VALUE"].joined(separator: "-")
        let license = AppLicenseRecord(serialNumber: secret)
        try licenseStorage.save(license, for: app.id)

        let data = try CatalogTransferDocument.encoded(
            apps: [app],
            protection: .licensesPlaintext,
            licenseStore: licenseStorage
        )
        let decoded = try CatalogTransferDocument.decode(data)
        let text = try #require(String(data: data, encoding: .utf8))

        #expect(text.contains(secret))
        #expect(decoded.licenses[app.id] == license)
    }

    @Test
    func catalogTransferReadsOnlyKnownLicenseRecords() throws {
        let licenseStorage = CountingLicenseStorage()
        let licensedApp = AppEntry(
            name: "Licensed Transfer Test",
            category: "Test",
            subcategory: "",
            files: []
        )
        let unlicensedApp = AppEntry(
            name: "Unlicensed Transfer Test",
            category: "Test",
            subcategory: "",
            files: []
        )
        let license = AppLicenseRecord(licenseType: "Test")
        try licenseStorage.save(license, for: licensedApp.id)

        let data = try CatalogTransferDocument.encoded(
            apps: [licensedApp, unlicensedApp],
            protection: .licensesPlaintext,
            licenseStore: licenseStorage
        )
        let decoded = try CatalogTransferDocument.decode(data)

        #expect(decoded.licenses == [licensedApp.id: license])
        #expect(licenseStorage.exportReads == [licensedApp.id])
    }

    @Test
    func quarantinesOversizedCatalogInsteadOfLoadingIt() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let fileURL = directory.appendingPathComponent("catalog.json")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: fileURL)
        try handle.truncate(atOffset: 100_000_001)
        try handle.close()

        let loaded = try CatalogPersistence(fileURL: fileURL).load()
        let remainingFiles = try FileManager.default.contentsOfDirectory(
            atPath: directory.path
        )

        #expect(loaded == nil)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
        #expect(remainingFiles.contains { $0.contains("oversized-") })
        try? FileManager.default.removeItem(at: directory)
    }

    @Test @MainActor
    func deletesOnlyCatalogEntry() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(persistence: CatalogPersistence(fileURL: fileURL))
        let app = AppEntry(
            name: "Löschtest",
            category: "Test",
            subcategory: "",
            files: []
        )

        store.add(app)
        store.delete(app)

        #expect(store.apps.isEmpty)
        #expect(try CatalogPersistence(fileURL: fileURL).load()?.isEmpty == true)
        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
    }

    @Test @MainActor
    func deletesEntireCatalogAndPrivateLicenses() throws {
        let licenseStorage = InMemoryLicenseStorage()
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL),
            licenseStorage: licenseStorage
        )
        let first = AppEntry(
            name: "First Test App",
            category: "Test",
            subcategory: "",
            files: []
        )
        let second = AppEntry(
            name: "Second Test App",
            category: "Test",
            subcategory: "",
            files: []
        )
        let firstTestValue = "TEST-FIRST"
        let secondTestValue = "TEST-SECOND"
        defer {
            try? FileManager.default.removeItem(
                at: fileURL.deletingLastPathComponent()
            )
        }
        try licenseStorage.save(
            AppLicenseRecord(serialNumber: firstTestValue),
            for: first.id
        )
        try licenseStorage.save(
            AppLicenseRecord(serialNumber: secondTestValue),
            for: second.id
        )
        store.add(first)
        store.add(second)

        store.deleteAll()

        #expect(store.apps.isEmpty)
        #expect(store.selectedAppID == nil)
        #expect(try CatalogPersistence(fileURL: fileURL).load()?.isEmpty == true)
        #expect(licenseStorage.load(for: first.id) == nil)
        #expect(licenseStorage.load(for: second.id) == nil)
    }

    @Test @MainActor
    func localCatalogSeparatesIconsWhileExportKeepsThem() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fileURL = directory.appendingPathComponent("catalog.json")
        let store = makeCatalogStore(
            persistence: CatalogPersistence(fileURL: fileURL)
        )
        let icon = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        ))
        let app = AppEntry(
            name: "Separated Icon Test",
            category: "Test",
            subcategory: "",
            iconData: icon,
            files: []
        )

        store.add(app)
        let localText = try String(contentsOf: fileURL, encoding: .utf8)
        let exported = try CatalogDocument(
            apps: store.exportApps()
        ).encoded()
        let decoded = try CatalogDocument.decode(exported)

        #expect(!localText.contains("\"iconData\""))
        #expect(localText.contains("\"iconFileName\""))
        #expect(decoded.apps.first?.iconData != nil)

        store.delete(try #require(store.apps.first))
        try? FileManager.default.removeItem(at: directory)
    }

    @Test
    func legacyCatalogEntriesDecodeWithoutTags() throws {
        let app = AppEntry(
            name: "Legacy App",
            category: "Test",
            subcategory: "",
            files: []
        )
        var object = try #require(
            JSONSerialization.jsonObject(
                with: JSONEncoder().encode(app)
            ) as? [String: Any]
        )
        object.removeValue(forKey: "tags")
        let data = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(AppEntry.self, from: data)

        #expect(decoded.tags.isEmpty)
    }
}
