import Foundation

extension CatalogStore {
    func confirmWebsite(_ rawValue: String, for appID: AppEntry.ID) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = URL(string: value)?.scheme == nil
            ? URL(string: "https://\(value)")
            : URL(string: value)
        guard let url else {
            return
        }
        apps[index].homepage = Self.homepageURL(fromConfirmedURL: url)
        if Self.isGitHubURL(url) {
            apps[index].githubURL = Self.repositoryURL(fromGitHubURL: url) ?? url
            if Self.isGitHubReleaseURL(url), apps[index].downloadURL == nil {
                apps[index].downloadURL = url
            }
        } else if Self.isAppStoreURL(url) || Self.isDirectDownloadURL(url) {
            apps[index].downloadURL = url
        }
        ConfirmedMetadataMatchStore.shared.confirm(
            appName: apps[index].name,
            url: url
        )
        apps[index].websitePromptSuppressed = false
        var customizations = apps[index].customizations
        customizations.links = true
        apps[index].userCustomizations = customizations
        promptedWebsiteAppIDs.insert(appID)
        pendingWebsitePrompt = nil
        persist()
        Task {
            await enrichFromConfirmedWebsite(for: appID)
        }
        updateWebsiteReviewSummaryAfterChange()
    }

    func enrichFromConfirmedWebsite(for appID: AppEntry.ID) async {
        guard let app = apps.first(where: { $0.id == appID }),
              let homepage = app.homepage
        else {
            return
        }
        let needsIcon = !app.customizations.icon
            && app.iconOrigin != .manual
            && app.iconOrigin != .localBundle

        if let githubURL = app.githubURL,
           let githubMetadata = await GitHubRepositoryLookup.shared.metadata(
                for: githubURL,
                category: app.category,
                subcategory: app.subcategory,
                needsIcon: needsIcon
           ),
           let index = apps.firstIndex(where: { $0.id == appID })
        {
            applyConfirmedGitHubMetadata(
                githubMetadata,
                homepage: homepage,
                to: index
            )
        }

        guard let metadata = await WebMetadataLookup.shared.metadata(
                for: homepage,
                needsIcon: needsIcon
              ),
              let index = apps.firstIndex(where: { $0.id == appID })
        else {
            return
        }

        if let iconData = metadata.iconData,
           !apps[index].customizations.icon,
           apps[index].iconOrigin != .manual,
           apps[index].iconOrigin != .localBundle,
           isAcceptableAutomaticOnlineIcon(iconData, for: apps[index])
        {
            IconStore.shared.delete(fileName: apps[index].iconFileName)
            apps[index].iconFileName = nil
            apps[index].iconData = iconData
            apps[index].iconOrigin = .website
            apps[index] = migrateIcon(in: apps[index])
            addSource("Bestätigte Herstellerseite", to: index)
        }
        if let description = metadata.description,
           !description.isEmpty,
           AppMetadataEnricher.needsDescriptionExpansion(apps[index].details),
           !apps[index].customizations.description
        {
            recordDescription(
                description,
                source: "Bestätigte Herstellerseite",
                sourceURL: homepage,
                for: appID
            )
        }
        persist()
    }

    private func applyConfirmedGitHubMetadata(
        _ metadata: GitHubRepositoryLookup.Metadata,
        homepage: URL,
        to index: Int
    ) {
        if apps[index].githubURL == nil {
            apps[index].githubURL = metadata.projectURL
        }
        if apps[index].downloadURL == nil {
            apps[index].downloadURL = metadata.downloadURL
        }
        if let homepageURL = metadata.homepageURL,
           apps[index].homepage == homepage {
            apps[index].homepage = homepageURL
        }
        if let iconData = metadata.iconData,
           !apps[index].customizations.icon,
           apps[index].iconOrigin != .manual,
           apps[index].iconOrigin != .localBundle,
           isAcceptableAutomaticOnlineIcon(iconData, for: apps[index])
        {
            IconStore.shared.delete(fileName: apps[index].iconFileName)
            apps[index].iconFileName = nil
            apps[index].iconData = iconData
            apps[index].iconOrigin = .website
            apps[index] = migrateIcon(in: apps[index])
        }
        if let description = metadata.description,
           !description.isEmpty,
           AppMetadataEnricher.needsDescriptionExpansion(apps[index].details),
           !apps[index].customizations.description
        {
            recordDescription(
                description,
                source: "Bestätigtes GitHub-Projekt",
                sourceURL: metadata.projectURL,
                for: apps[index].id
            )
        }
        addSource("Bestätigtes GitHub-Projekt", to: index)
    }

    func dismissWebsitePrompt(for appID: AppEntry.ID) {
        promptedWebsiteAppIDs.insert(appID)
        pendingWebsitePrompt = nil
    }

    func suppressWebsitePrompt(for appID: AppEntry.ID) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        apps[index].websitePromptSuppressed = true
        promptedWebsiteAppIDs.insert(appID)
        pendingWebsitePrompt = nil
        persist()
        updateWebsiteReviewSummaryAfterChange()
    }

    func allowWebsitePrompt(for appID: AppEntry.ID) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        apps[index].websitePromptSuppressed = false
        promptedWebsiteAppIDs.remove(appID)
        persist()
        updateWebsiteReviewSummaryAfterChange()
    }

    func needsReview(_ app: AppEntry) -> Bool {
        !app.suggestions.isEmpty
            || !hasValidIcon(app)
            || app.homepage == nil
            || AppMetadataEnricher.needsDescriptionExpansion(app.details)
    }

    func needsWebsiteReview(_ app: AppEntry) -> Bool {
        if app.suggestions.contains(where: { $0.kind == .homepage }) {
            return false
        }
        if isLowValueInstallerMetadataPrompt(app) {
            return false
        }
        switch app.onlineLookupStatus {
        case .failed, .needsReview:
            return true
        case .open, .running, .found, nil:
            return false
        }
    }

    private static func homepageURL(fromConfirmedURL url: URL) -> URL {
        if let repositoryURL = repositoryURL(fromGitHubURL: url) {
            return repositoryURL
        }
        if isDirectDownloadURL(url) || isAppStoreURL(url) {
            return siteRootURL(for: url) ?? url
        }
        return url
    }

    private static func siteRootURL(for url: URL) -> URL? {
        guard let scheme = url.scheme,
              let host = url.host
        else {
            return nil
        }
        return URL(string: "\(scheme)://\(host)")
    }

    private static func isAppStoreURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else {
            return false
        }
        return host == "apps.apple.com" || host.hasSuffix(".apps.apple.com")
    }

    private static func isGitHubURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com" || host.hasSuffix(".github.com")
    }

    static func isGitHubReleaseURL(_ url: URL) -> Bool {
        isGitHubURL(url)
            && url.path
                .split(separator: "/")
                .map(String.init)
                .contains("releases")
    }

    static func repositoryURL(fromGitHubURL url: URL) -> URL? {
        guard isGitHubURL(url) else {
            return nil
        }
        let components = url.path
            .split(separator: "/")
            .map(String.init)
        guard components.count >= 2 else {
            return nil
        }
        return URL(string: "https://github.com/\(components[0])/\(components[1])")
    }

    private static func isDirectDownloadURL(_ url: URL) -> Bool {
        ["dmg", "pkg", "zip"].contains(url.pathExtension.lowercased())
    }

    private func isLowValueInstallerMetadataPrompt(_ app: AppEntry) -> Bool {
        guard !app.files.isEmpty,
              app.files.allSatisfy({ $0.fileType != "app" })
        else {
            return false
        }
        let normalized = ([app.name, app.subcategory] + app.files.map(\.fileName))
            .joined(separator: " ")
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: .current
            )
            .lowercased()
        return [
            "activation",
            "runtime",
            "icon pack",
            "plugin",
            "cleaner tool",
            "helper",
            "uninstaller"
        ].contains { normalized.contains($0) }
    }

    private func offerWebsitePromptIfNeeded() {
        summarizeWebsiteReview(foundCount: apps.count)
    }

    func summarizeWebsiteReview(foundCount: Int) {
        let unresolvedCount = appsNeedingWebsiteReview.count
        guard unresolvedCount > 0 else {
            websiteReviewSummary = nil
            return
        }
        websiteReviewSummary = WebsiteReviewSummary(
            foundCount: foundCount,
            unresolvedCount: unresolvedCount
        )
    }

    func updateWebsiteReviewSummaryAfterChange() {
        guard let summary = websiteReviewSummary else {
            return
        }
        summarizeWebsiteReview(foundCount: summary.foundCount)
    }
}
