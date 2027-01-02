import Foundation

extension CatalogStore {
    func acceptSuggestion(_ suggestionID: CatalogSuggestion.ID, for appID: AppEntry.ID) {
        guard let index = apps.firstIndex(where: { $0.id == appID }),
              let suggestion = apps[index].suggestions.first(
                where: { $0.id == suggestionID }
              )
        else {
            return
        }
        switch suggestion.kind {
        case .description:
            apps[index].details = AppMetadataEnricher.expandedDescription(
                sourceText: suggestion.value,
                category: apps[index].category,
                subcategory: apps[index].subcategory,
                keywords: apps[index].keywords
            )
            apps[index].summary = AppMetadataEnricher.summary(
                from: suggestion.value
            )
        case .homepage:
            apps[index].homepage = URL(string: suggestion.value)
        case .download:
            apps[index].downloadURL = URL(string: suggestion.value)
        case .github:
            apps[index].githubURL = URL(string: suggestion.value)
        case .icon:
            break
        }
        rememberConfirmedMatch(
            suggestion: suggestion,
            appName: apps[index].name
        )
        addSource(suggestion.sourceLabel, to: index)
        if suggestion.kind == .description {
            apps[index].reviewSuggestions = apps[index].suggestions.filter {
                $0.kind != .description
            }
        } else {
            removeSuggestion(suggestionID, from: index)
        }
        if !needsReview(apps[index]) {
            apps[index].reviewStatus = .confirmed
        }
        persist()
        if suggestion.kind == .homepage {
            Task {
                await enrichFromConfirmedWebsite(for: appID)
            }
        }
    }

    func dismissSuggestion(_ suggestionID: CatalogSuggestion.ID, for appID: AppEntry.ID) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        if let suggestion = apps[index].suggestions.first(
            where: { $0.id == suggestionID }
        ) {
            rememberRejectedMatch(
                suggestion: suggestion,
                appName: apps[index].name
            )
        }
        removeSuggestion(suggestionID, from: index)
        persist()
    }

    func resolveReview(for appID: AppEntry.ID) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        apps[index].reviewSuggestions = []
        apps[index].reviewStatus = .confirmed
        persist()
    }

    func pruneInvalidSuggestions(at index: Int) {
        let appName = apps[index].name
        let suggestions = apps[index].suggestions.filter { suggestion in
            guard suggestion.kind == .homepage
                    || suggestion.kind == .download
                    || suggestion.kind == .github
                    || suggestion.kind == .icon
            else {
                return true
            }
            let valueURL = URL(string: suggestion.value)
            return !MetadataMatchScorer.hasConflictingProductQualifier(
                appName: appName,
                candidateURL: valueURL ?? suggestion.sourceURL
            )
        }
        if suggestions.count != apps[index].suggestions.count {
            apps[index].reviewSuggestions = suggestions
        }
    }

    func addSuggestion(_ suggestion: CatalogSuggestion, to index: Int) {
        guard !isRejectedSuggestion(suggestion, appName: apps[index].name)
        else {
            return
        }
        guard !isConfirmedSuggestion(suggestion, appName: apps[index].name)
        else {
            return
        }
        var suggestions = apps[index].suggestions
        if let duplicateIndex = suggestions.firstIndex(where: {
            shouldDeduplicateSuggestion($0, with: suggestion)
        }) {
            if shouldReplaceDuplicateSuggestion(
                suggestions[duplicateIndex],
                with: suggestion
            ) {
                suggestions[duplicateIndex] = suggestion
                apps[index].reviewSuggestions = suggestions
                apps[index].reviewStatus = .needsReview
            }
            return
        }
        guard !suggestions.contains(where: {
            $0.kind == suggestion.kind
                && $0.value.caseInsensitiveCompare(suggestion.value)
                    == .orderedSame
        }) else {
            return
        }
        suggestions.append(suggestion)
        apps[index].reviewSuggestions = suggestions
        apps[index].reviewStatus = .needsReview
    }

    func deduplicatedSuggestions(
        _ suggestions: [CatalogSuggestion]
    ) -> [CatalogSuggestion] {
        var deduplicated: [CatalogSuggestion] = []
        for suggestion in suggestions {
            if let duplicateIndex = deduplicated.firstIndex(where: {
                shouldDeduplicateSuggestion($0, with: suggestion)
            }) {
                if shouldReplaceDuplicateSuggestion(
                    deduplicated[duplicateIndex],
                    with: suggestion
                ) {
                    deduplicated[duplicateIndex] = suggestion
                }
            } else {
                deduplicated.append(suggestion)
            }
        }
        return deduplicated
    }

    private func shouldDeduplicateSuggestion(
        _ lhs: CatalogSuggestion,
        with rhs: CatalogSuggestion
    ) -> Bool {
        if suggestionDuplicateKey(lhs) == suggestionDuplicateKey(rhs) {
            return true
        }
        if isITunesDescription(lhs), isITunesDescription(rhs) {
            return true
        }
        return isAppleSuggestion(lhs)
            && isAppleSuggestion(rhs)
            && normalizedSuggestionValue(lhs)
                == normalizedSuggestionValue(rhs)
    }

    private func shouldReplaceDuplicateSuggestion(
        _ existing: CatalogSuggestion,
        with replacement: CatalogSuggestion
    ) -> Bool {
        if isITunesDescription(existing), isITunesDescription(replacement) {
            return replacement.value.count > existing.value.count
        }
        return suggestionConfidence(replacement) > suggestionConfidence(existing)
    }

    private func suggestionDuplicateKey(_ suggestion: CatalogSuggestion) -> String {
        [
            suggestion.sourceLabel
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased(),
            normalizedSuggestionValue(suggestion)
        ].joined(separator: "\u{1F}")
    }

    private func normalizedSuggestionValue(_ suggestion: CatalogSuggestion) -> String {
        suggestion.value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func isAppleSuggestion(_ suggestion: CatalogSuggestion) -> Bool {
        let source = suggestion.sourceLabel
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return source.hasPrefix("itunes") || source.hasPrefix("apple")
    }

    private func isITunesDescription(_ suggestion: CatalogSuggestion) -> Bool {
        suggestion.kind == .description
            && suggestion.sourceLabel
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .caseInsensitiveCompare("iTunes") == .orderedSame
    }

    private func suggestionConfidence(_ suggestion: CatalogSuggestion) -> Int {
        let source = suggestion.sourceLabel
        if source
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .hasPrefix("itunes")
        {
            return 100
        }
        guard let percentRange = source.range(of: #"\d+\s*%"#, options: .regularExpression)
        else {
            return 0
        }
        return Int(
            source[percentRange].filter(\.isNumber)
        ) ?? 0
    }

    func addDescriptionSuggestion(
        _ description: String,
        source: String,
        sourceURL: URL?,
        sourceIdentifier: String? = nil,
        to index: Int
    ) {
        let language = DescriptionLanguageProcessor.detectedLanguage(
            for: description
        )
        addSuggestion(
            CatalogSuggestion(
                kind: .description,
                value: description,
                sourceLabel: source,
                sourceURL: sourceURL,
                sourceIdentifier: sourceIdentifier,
                detectedLanguage: language,
                needsTranslation: false
            ),
            to: index
        )
    }

    private func isRejectedSuggestion(
        _ suggestion: CatalogSuggestion,
        appName: String
    ) -> Bool {
        if ConfirmedMetadataMatchStore.shared.isRejected(
            appName: appName,
            suggestionKind: suggestion.kind.rawValue,
            value: suggestion.value
        ) {
            return true
        }
        for url in rememberedURLs(for: suggestion) {
            if ConfirmedMetadataMatchStore.shared.isRejected(
                appName: appName,
                url: url
            ) {
                return true
            }
        }
        guard let identifier = suggestion.sourceIdentifier,
              identifier.hasPrefix("apple:"),
              let trackID = Int(identifier.dropFirst("apple:".count))
        else {
            return false
        }
        return ConfirmedMetadataMatchStore.shared.isRejected(
            appName: appName,
            appleTrackID: trackID
        )
    }

    private func isConfirmedSuggestion(
        _ suggestion: CatalogSuggestion,
        appName: String
    ) -> Bool {
        if ConfirmedMetadataMatchStore.shared.isConfirmed(
            appName: appName,
            suggestionKind: suggestion.kind.rawValue,
            value: suggestion.value
        ) {
            return true
        }
        for url in rememberedURLs(for: suggestion) {
            if ConfirmedMetadataMatchStore.shared.isConfirmed(
                appName: appName,
                url: url
            ) {
                return true
            }
        }
        guard let identifier = suggestion.sourceIdentifier,
              identifier.hasPrefix("apple:"),
              let trackID = Int(identifier.dropFirst("apple:".count))
        else {
            return false
        }
        return ConfirmedMetadataMatchStore.shared.isConfirmed(
            appName: appName,
            appleTrackID: trackID
        )
    }

    private func rememberConfirmedMatch(
        suggestion: CatalogSuggestion,
        appName: String
    ) {
        ConfirmedMetadataMatchStore.shared.confirm(
            appName: appName,
            suggestionKind: suggestion.kind.rawValue,
            value: suggestion.value
        )
        for sourceURL in rememberedURLs(for: suggestion) {
            ConfirmedMetadataMatchStore.shared.confirm(
                appName: appName,
                url: sourceURL
            )
        }
        guard let identifier = suggestion.sourceIdentifier,
              identifier.hasPrefix("apple:"),
              let trackID = Int(identifier.dropFirst("apple:".count))
        else {
            return
        }
        ConfirmedMetadataMatchStore.shared.confirm(
            appName: appName,
            appleTrackID: trackID
        )
    }

    private func rememberRejectedMatch(
        suggestion: CatalogSuggestion,
        appName: String
    ) {
        ConfirmedMetadataMatchStore.shared.reject(
            appName: appName,
            suggestionKind: suggestion.kind.rawValue,
            value: suggestion.value
        )
        for sourceURL in rememberedURLs(for: suggestion) {
            ConfirmedMetadataMatchStore.shared.reject(
                appName: appName,
                url: sourceURL
            )
        }
        guard let identifier = suggestion.sourceIdentifier,
              identifier.hasPrefix("apple:"),
              let trackID = Int(identifier.dropFirst("apple:".count))
        else {
            return
        }
        ConfirmedMetadataMatchStore.shared.reject(
            appName: appName,
            appleTrackID: trackID
        )
    }

    private func rememberedURLs(for suggestion: CatalogSuggestion) -> [URL] {
        var urls: [URL] = []
        if let sourceURL = suggestion.sourceURL {
            urls.append(sourceURL)
        }
        switch suggestion.kind {
        case .homepage, .download, .github:
            if let valueURL = URL(string: suggestion.value) {
                urls.append(valueURL)
            }
        case .description, .icon:
            break
        }
        return Array(Set(urls))
    }

    func matchLabel(
        _ source: String,
        match: MetadataMatchScore
    ) -> String {
        let percent = Int((match.value * 100).rounded())
        return "\(source) · \(percent) % Übereinstimmung"
    }

    func recordDescription(
        _ description: String,
        source: String,
        sourceURL: URL? = nil,
        for appID: AppEntry.ID
    ) {
        guard let index = apps.firstIndex(where: { $0.id == appID }),
              !apps[index].customizations.description
        else {
            return
        }
        let targetLanguage = targetLanguageProvider()
        if DescriptionLanguageProcessor.isGermanTarget(targetLanguage) {
            addSuggestion(
                CatalogSuggestion(
                    kind: .description,
                    value: description,
                    sourceLabel: source,
                    sourceURL: sourceURL,
                    detectedLanguage: DescriptionLanguageProcessor
                        .detectedLanguage(for: description),
                    needsTranslation: false
                ),
                to: index
            )
            return
        }
        let language = DescriptionLanguageProcessor.detectedLanguage(
            for: description
        )
        if DescriptionLanguageProcessor.matches(
            language,
            targetLanguage: targetLanguage
        ) {
            apps[index].details = AppMetadataEnricher.expandedDescription(
                sourceText: description,
                category: apps[index].category,
                subcategory: apps[index].subcategory,
                keywords: apps[index].keywords
            )
            if AppMetadataEnricher.isPlaceholderSummary(apps[index].summary) {
                apps[index].summary = AppMetadataEnricher.summary(
                    from: description
                )
            }
            addSource(source, to: index)
        } else {
            addSuggestion(
                CatalogSuggestion(
                    kind: .description,
                    value: description,
                    sourceLabel: source,
                    sourceURL: sourceURL,
                    detectedLanguage: language,
                    needsTranslation: false
                ),
                to: index
            )
        }
    }

    private func removeSuggestion(
        _ suggestionID: CatalogSuggestion.ID,
        from index: Int
    ) {
        apps[index].reviewSuggestions = apps[index].suggestions.filter {
            $0.id != suggestionID
        }
        if !needsReview(apps[index]) {
            apps[index].reviewStatus = .confirmed
        }
    }

    func addSource(_ source: String, to index: Int) {
        var sources = apps[index].metadataSources ?? []
        if !sources.contains(source) {
            sources.append(source)
        }
        apps[index].metadataSources = sources
    }
}
