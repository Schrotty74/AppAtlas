import Foundation

extension CatalogStore {
    func applyOnlineMetadata(
        _ metadata: AppleArtworkLookup.Metadata,
        iconData: Data?,
        to appID: AppEntry.ID,
        shouldPersist: Bool = true
    ) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        guard metadata.match.decision == .automatic else {
            let identifier = "apple:\(metadata.trackID)"
            if !apps[index].customizations.links {
                if let homepage = metadata.homepage {
                    addSuggestion(
                        CatalogSuggestion(
                            kind: .homepage,
                            value: homepage.absoluteString,
                            sourceLabel: matchLabel(
                                "Apple",
                                match: metadata.match
                            ),
                            sourceURL: homepage,
                            sourceIdentifier: identifier
                        ),
                        to: index
                    )
                }
                if let downloadURL = metadata.downloadURL {
                    addSuggestion(
                        CatalogSuggestion(
                            kind: .download,
                            value: downloadURL.absoluteString,
                            sourceLabel: matchLabel(
                                "Apple",
                                match: metadata.match
                            ),
                            sourceURL: downloadURL,
                            sourceIdentifier: identifier
                        ),
                        to: index
                    )
                }
            }
            if let description = metadata.description,
               AppMetadataEnricher.needsDescriptionExpansion(
                   apps[index].details
               )
            {
                addDescriptionSuggestion(
                    description,
                    source: matchLabel("Apple", match: metadata.match),
                    sourceURL: metadata.homepage ?? metadata.downloadURL,
                    sourceIdentifier: identifier,
                    to: index
                )
            }
            if shouldPersist {
                persist()
            }
            return
        }
        if apps[index].developer == nil {
            apps[index].developer = metadata.developer
        }
        if !apps[index].customizations.links {
            if apps[index].homepage == nil,
               let homepage = metadata.homepage {
                apps[index].homepage = homepage
            }
            if let downloadURL = metadata.downloadURL {
                apps[index].downloadURL = downloadURL
            }
        }
        if !hasValidIcon(apps[index]),
           !apps[index].customizations.icon,
           let iconData,
           isAcceptableAutomaticOnlineIcon(iconData, for: apps[index])
        {
            apps[index].iconData = iconData
            apps[index].iconOrigin = .iTunes
            apps[index] = migrateIcon(in: apps[index])
            addSource("iTunes", to: index)
        }
        if AppMetadataEnricher.needsDescriptionExpansion(apps[index].details),
           !apps[index].customizations.description,
           let description = metadata.description,
           !description.isEmpty
        {
            recordDescription(description, source: "iTunes", for: appID)
        }
        if metadata.homepage != nil || metadata.downloadURL != nil {
            addSource("iTunes", to: index)
        }
        if shouldPersist {
            persist()
        }
    }

    func applyLocalFastScanMetadata() {
        for index in apps.indices {
            applyLocalFastScanMetadata(at: index)
        }
    }

    func applyLocalFastScanMetadata(to appID: AppEntry.ID) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        applyLocalFastScanMetadata(at: index)
    }

    private func applyLocalFastScanMetadata(at index: Int) {
        if shouldReplaceIcon(in: apps[index]),
           let iconData = InstalledAppIconCatalog.shared.compactIconData(
            for: apps[index].name
           )
        {
            apps[index].iconData = iconData
            apps[index].iconOrigin = .localBundle
            apps[index] = migrateIcon(in: apps[index])
            addSource("Lokal installierte App", to: index)
        }

        guard !apps[index].customizations.links else {
            return
        }
        applyConfirmedURLs(to: index)
        applyKnownLocalMetadata(to: index)
        applyHomebrewCaskMetadata(to: index)
        applySetappCatalogMetadata(to: index)
    }

    private func applyConfirmedURLs(to index: Int) {
        let store = ConfirmedMetadataMatchStore.shared
        var urls = store.confirmedURLs(for: apps[index].name)
        if let homepage = apps[index].homepage {
            urls.append(contentsOf: store.confirmedURLs(
                matchingHomepage: homepage
            ))
        }
        for url in Array(Set(urls)).sorted(by: {
            $0.absoluteString.localizedStandardCompare($1.absoluteString)
                == .orderedAscending
        }) {
            guard let host = url.host?.lowercased() else {
                continue
            }
            if host == "github.com" || host.hasSuffix(".github.com") {
                if Self.isGitHubReleaseURL(url), apps[index].downloadURL == nil {
                    apps[index].downloadURL = url
                    addSource("Bestätigte lokale Zuordnung", to: index)
                }
                if apps[index].githubURL == nil {
                    apps[index].githubURL = Self.repositoryURL(fromGitHubURL: url) ?? url
                    addSource("Bestätigte lokale Zuordnung", to: index)
                }
            } else if host == "apps.apple.com" || host.hasSuffix(".apps.apple.com") {
                if apps[index].downloadURL == nil {
                    apps[index].downloadURL = url
                    addSource("Bestätigte lokale Zuordnung", to: index)
                }
            } else if apps[index].homepage == nil {
                apps[index].homepage = url
                addSource("Bestätigte lokale Zuordnung", to: index)
            }
        }
    }

    private func applyKnownLocalMetadata(to index: Int) {
        guard let metadata = LocalKnownMetadataLookup.metadata(for: apps[index])
        else {
            return
        }
        if apps[index].homepage == nil, let homepage = metadata.homepage {
            apps[index].homepage = homepage
            addSource("Lokaler Hersteller-Hinweis", to: index)
        }
        if apps[index].downloadURL == nil, let downloadURL = metadata.downloadURL {
            apps[index].downloadURL = downloadURL
            addSource("Lokaler Hersteller-Hinweis", to: index)
        }
        if apps[index].githubURL == nil, let githubURL = metadata.githubURL {
            apps[index].githubURL = githubURL
            addSource("Lokaler Hersteller-Hinweis", to: index)
        }
    }

    private func applyHomebrewCaskMetadata(to index: Int) {
        guard let metadata = homebrewCaskMetadataCache.metadata(
            for: apps[index]
        ) else {
            return
        }
        if apps[index].homepage == nil, let homepage = metadata.homepage {
            apps[index].homepage = homepage
            addSource("Homebrew-Cask-Katalog", to: index)
        }
        if apps[index].downloadURL == nil, let downloadURL = metadata.downloadURL {
            apps[index].downloadURL = downloadURL
            addSource("Homebrew-Cask-Katalog", to: index)
        }
        if apps[index].githubURL == nil, let githubURL = metadata.githubURL {
            apps[index].githubURL = githubURL
            addSource("Homebrew-Cask-Katalog", to: index)
        }
        if let description = metadata.description,
           !description.isEmpty,
           AppMetadataEnricher.needsDescriptionExpansion(apps[index].details),
           !apps[index].customizations.description
        {
            recordDescription(
                description,
                source: "Homebrew-Cask-Katalog",
                for: apps[index].id
            )
        }
    }

    private func applySetappCatalogMetadata(to index: Int) {
        guard let metadata = setappCatalogMetadataCache.metadata(
            for: apps[index]
        ) else {
            return
        }
        if apps[index].downloadURL == nil {
            apps[index].downloadURL = metadata.catalogURL
            addSource("Setapp-Katalog", to: index)
        }
        if let description = metadata.description,
           !description.isEmpty,
           AppMetadataEnricher.needsDescriptionExpansion(apps[index].details),
           !apps[index].customizations.description
        {
            recordDescription(
                description,
                source: "Setapp-Katalog",
                for: apps[index].id
            )
        }
    }

    @discardableResult
    func applyFastResult(_ result: FastOnlineResult) -> Bool {
        let before = apps.first(where: { $0.id == result.appID })
        if let metadata = result.apple {
            applyOnlineMetadata(
                metadata,
                iconData: result.appleIconData,
                to: result.appID,
                shouldPersist: false
            )
        }
        if let metadata = result.github {
            applyGitHubMetadata(metadata, to: result.appID)
        }
        let savedITunesIcon = apps.first(where: { $0.id == result.appID })?
            .iconOrigin == .iTunes
        guard let index = apps.firstIndex(where: { $0.id == result.appID }),
              let metadata = result.website
        else {
            return hasAppChanged(result.appID, comparedTo: before)
        }
        if !savedITunesIcon,
           let iconData = metadata.iconData {
            if applyIconData(
                iconData,
                to: result.appID,
                shouldPersist: false
            ) {
                addSource("Herstellerseite", to: index)
            }
        }
        if let description = metadata.description,
           !description.isEmpty,
           AppMetadataEnricher.needsDescriptionExpansion(apps[index].details),
           !apps[index].customizations.description
        {
            recordDescription(
                description,
                source: "Herstellerseite",
                sourceURL: apps[index].homepage,
                for: result.appID
            )
        }
        return hasAppChanged(result.appID, comparedTo: before)
    }

    @discardableResult
    func applySlowResult(_ result: SlowOnlineResult) -> Bool {
        let before = apps.first(where: { $0.id == result.appID })
        guard let index = apps.firstIndex(where: { $0.id == result.appID }) else {
            return false
        }
        var confirmedHomepageURL: URL?
        if let homepage = result.homepage, apps[index].homepage == nil {
            if homepage.match.decision == .automatic {
                apps[index].homepage = homepage.url
                confirmedHomepageURL = homepage.url
                addSource("Bestätigte Websuche", to: index)
            } else {
                addSuggestion(
                    CatalogSuggestion(
                        kind: .homepage,
                        value: homepage.url.absoluteString,
                        sourceLabel: matchLabel(
                            "DuckDuckGo · mögliche Herstellerseite",
                            match: homepage.match
                        ),
                        sourceURL: homepage.url
                    ),
                    to: index
                )
            }
        }
        if let metadata = result.website {
            if let iconData = metadata.iconData {
                if applyIconData(
                    iconData,
                    to: result.appID,
                    shouldPersist: false
                ) {
                    addSource("Herstellerseite", to: index)
                }
            }
            if let description = metadata.description,
               !description.isEmpty,
               AppMetadataEnricher.needsDescriptionExpansion(apps[index].details),
               !apps[index].customizations.description
            {
                recordDescription(
                    description,
                    source: "Herstellerseite",
                    sourceURL: confirmedHomepageURL ?? apps[index].homepage,
                    for: result.appID
                )
            }
        }
        if let metadata = result.github {
            applyGitHubMetadata(metadata, to: result.appID)
        }
        if let reddit = result.reddit,
           AppMetadataEnricher.needsDescriptionExpansion(apps[index].details),
           !apps[index].customizations.description
        {
            addDescriptionSuggestion(
                reddit.description,
                source: "Reddit r/macapps (subjektiv)",
                sourceURL: reddit.sourceURL,
                to: index
            )
        }
        return hasAppChanged(result.appID, comparedTo: before)
    }

    private func applyGitHubMetadata(
        _ metadata: GitHubRepositoryLookup.Metadata,
        to appID: AppEntry.ID
    ) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        if metadata.match.decision == .automatic,
           !apps[index].customizations.links
        {
            apps[index].githubURL = metadata.projectURL
            apps[index].homepage = metadata.homepageURL ?? apps[index].homepage
            apps[index].downloadURL = metadata.downloadURL
        }
        if let iconData = metadata.iconData,
           metadata.match.decision == .automatic,
           shouldReplaceIcon(in: apps[index]),
           isAcceptableAutomaticOnlineIcon(iconData, for: apps[index])
        {
            apps[index].iconData = iconData
            apps[index].iconOrigin = .github
            apps[index] = migrateIcon(in: apps[index])
        }
        if let description = metadata.description,
           metadata.match.decision == .automatic
        {
            recordDescription(
                description,
                source: "GitHub-Repository",
                sourceURL: metadata.projectURL,
                for: appID
            )
        }
        if metadata.match.decision == .automatic {
            addSource("GitHub-Repository", to: index)
        } else {
            addSuggestion(
                CatalogSuggestion(
                    kind: .github,
                    value: metadata.projectURL.absoluteString,
                    sourceLabel: matchLabel("GitHub", match: metadata.match),
                    sourceURL: metadata.projectURL
                ),
                to: index
            )
            if let homepageURL = metadata.homepageURL {
                addSuggestion(
                    CatalogSuggestion(
                        kind: .homepage,
                        value: homepageURL.absoluteString,
                        sourceLabel: matchLabel(
                            "GitHub · mögliche Herstellerseite",
                            match: metadata.match
                        ),
                        sourceURL: metadata.projectURL
                    ),
                    to: index
                )
            }
            if let description = metadata.description {
                addDescriptionSuggestion(
                    description,
                    source: matchLabel("GitHub", match: metadata.match),
                    sourceURL: metadata.projectURL,
                    to: index
                )
            }
        }
    }

    private func hasAppChanged(
        _ appID: AppEntry.ID,
        comparedTo before: AppEntry?
    ) -> Bool {
        guard let before,
              let after = apps.first(where: { $0.id == appID })
        else {
            return false
        }
        return before != after
    }

    @discardableResult
    func applyIconData(
        _ iconData: Data,
        to appID: AppEntry.ID,
        shouldPersist: Bool = true
    ) -> Bool {
        guard iconData.count <= IconImageConverter.maximumStoredBytes,
              let index = apps.firstIndex(where: { $0.id == appID }),
              apps[index].iconOrigin != .iTunes,
              shouldReplaceIcon(in: apps[index]),
              isAcceptableAutomaticOnlineIcon(iconData, for: apps[index])
        else {
            return false
        }
        apps[index].iconData = iconData
        apps[index].iconOrigin = .website
        apps[index] = migrateIcon(in: apps[index])
        if shouldPersist {
            persist()
        }
        return true
    }

    private func clearAutomaticGitHubMetadata(at index: Int) {
        let sources = apps[index].metadataSources ?? []
        if sources == ["GitHub-Repository"] {
            apps[index].homepage = nil
            apps[index].downloadURL = nil
        }
        apps[index].githubURL = nil
        if apps[index].metadataSources?.contains("GitHub-Repository") == true {
            apps[index].metadataSources?.removeAll {
                $0 == "GitHub-Repository"
            }
        }
        if apps[index].iconOrigin == .github {
            IconStore.shared.delete(fileName: apps[index].iconFileName)
            apps[index].iconFileName = nil
            apps[index].iconData = nil
            apps[index].iconOrigin = nil
        }
    }

    func repairIncorrectAutomaticIconProtection(at index: Int) {
        guard apps[index].customizations.icon,
              apps[index].iconOrigin == nil,
              let sources = apps[index].metadataSources,
              sources.contains("iTunes"),
              apps[index].githubURL != nil
        else {
            return
        }
        var customizations = apps[index].customizations
        customizations.icon = false
        apps[index].userCustomizations = customizations
        apps[index].iconOrigin = .iTunes
    }
}
