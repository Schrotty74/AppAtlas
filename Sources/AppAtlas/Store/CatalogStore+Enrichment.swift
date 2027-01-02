import Foundation

extension CatalogStore {
    func enrichCatalog() async {
        guard enrichmentTask == nil else {
            return
        }
        isEnriching = true
        isEnrichmentPaused = false
        enrichmentProgress = "0 / 0"
        websiteReviewSummary = nil
        enrichmentTask = Task { [weak self] in
            await self?.runOnlineEnrichment()
        }
    }

    func isRefreshingApp(_ appID: AppEntry.ID) -> Bool {
        refreshingAppIDs.contains(appID)
    }

    func refreshApp(_ app: AppEntry) async {
        await refreshApp(id: app.id)
    }

    func refreshApp(id appID: AppEntry.ID) async {
        guard !refreshingAppIDs.contains(appID),
              apps.contains(where: { $0.id == appID })
        else {
            return
        }
        refreshingAppIDs.insert(appID)
        defer {
            refreshingAppIDs.remove(appID)
        }

        prepareForOnlineRefresh(appID)
        try? await homebrewCaskMetadataCache.refresh()
        try? await setappCatalogMetadataCache.refresh()
        applyLocalFastScanMetadata(to: appID)
        persist()

        guard let app = apps.first(where: { $0.id == appID }) else {
            return
        }
        markOnlineLookupStatus(.running, for: appID)
        let fastResult = await OnlineEnrichmentLookup.fastResult(for: app)
        let fastChanged = applyFastResult(fastResult)
        updateOnlineLookupStatus(
            for: appID,
            changed: fastChanged,
            recordMiss: !OnlineUpdateSettings.extendedSearchEnabled
        )
        persist()

        if OnlineUpdateSettings.extendedSearchEnabled,
           let refreshedApp = apps.first(where: { $0.id == appID }),
           !hasCompleteOnlineMetadata(refreshedApp)
        {
            markOnlineLookupStatus(.running, for: appID)
            let slowResult = await OnlineEnrichmentLookup.slowResult(
                for: refreshedApp
            )
            let slowChanged = applySlowResult(slowResult)
            updateOnlineLookupStatus(
                for: appID,
                changed: slowChanged,
                recordMiss: true
            )
            persist()
        }

        if let index = apps.firstIndex(where: { $0.id == appID }),
           needsReview(apps[index])
        {
            apps[index].reviewStatus = .needsReview
        }
        updateWebsiteReviewSummaryAfterChange()
        persist()
    }

    func pauseEnrichment() {
        isEnrichmentPaused = true
    }

    func resumeEnrichment() {
        isEnrichmentPaused = false
    }

    func cancelEnrichment() {
        enrichmentTask?.cancel()
        enrichmentTask = nil
        isEnriching = false
        isEnrichmentPaused = false
        enrichmentProgress = ""
        for index in apps.indices
            where apps[index].onlineLookupStatus == .running
        {
            apps[index].onlineLookupStatus = .open
        }
        persist()
    }

    private func runOnlineEnrichment() async {
        isEnriching = true
        lastEnrichmentPersistDate = nil
        let measurement = ProcessUsageMeasurement()
        var measuredAppCount = 0
        let concurrency = OnlineUpdateSettings.currentConcurrency
        let usesExtendedSearch = OnlineUpdateSettings.extendedSearchEnabled
        defer {
            measurement.result(
                concurrency: concurrency,
                appCount: measuredAppCount
            ).save()
            isEnriching = false
            isEnrichmentPaused = false
            enrichmentProgress = ""
            enrichmentTask = nil
            persist()
        }

        let initialIconState = await Self.iconState(for: apps)
        for index in apps.indices {
            pruneInvalidSuggestions(at: index)
            if initialIconState.missing.contains(apps[index].id) {
                clearMissingIconReference(at: index, isKnownMissing: true)
            }
            repairIncorrectAutomaticIconProtection(at: index)
            if initialIconState.invalid.contains(apps[index].id) {
                IconStore.shared.delete(fileName: apps[index].iconFileName)
                apps[index].iconFileName = nil
                apps[index].iconData = nil
            }
            if let homepage = apps[index].homepage,
               !OfficialWebsiteLookup.isOfficialCandidate(homepage)
            {
                apps[index].homepage = nil
            }
        }
        removeDuplicateAutomaticOnlineIcons()
        enrichmentProgress = "Homebrew-Cask-Katalog wird aktualisiert"
        try? await homebrewCaskMetadataCache.refresh()
        enrichmentProgress = "Setapp-Katalog wird aktualisiert"
        try? await setappCatalogMetadataCache.refresh()
        applyLocalFastScanMetadata()
        persist()
        let validIconIDs = await Self.validIconIDs(for: apps)

        let candidates = apps.filter {
            needsOnlineMetadata($0, hasValidIcon: validIconIDs.contains($0.id))
                && (
                    usesExtendedSearch
                        || !OnlineEnrichmentAttemptCache.shared.shouldSkip($0)
                )
        }
        measuredAppCount = candidates.count
        await runFastOnlineEnrichment(
            candidates,
            concurrency: concurrency,
            total: candidates.count,
            recordMisses: !usesExtendedSearch
        )

        if usesExtendedSearch {
            let refreshedValidIconIDs = await Self.validIconIDs(for: apps)
            let candidateIDs = Set(candidates.map(\.id))
            let remaining = apps.filter {
                candidateIDs.contains($0.id)
                    && !hasCompleteOnlineMetadata(
                        $0,
                        hasValidIcon: refreshedValidIconIDs.contains($0.id)
                    )
            }
            measuredAppCount += remaining.count
            await runSlowOnlineEnrichment(
                remaining,
                concurrency: concurrency,
                completedOffset: candidates.count,
                total: candidates.count + remaining.count
            )
        }

        for index in apps.indices where needsReview(apps[index]) {
            apps[index].reviewStatus = .needsReview
        }
        persist()
        summarizeWebsiteReview(foundCount: apps.count)
    }

    private func needsOnlineMetadata(_ app: AppEntry) -> Bool {
        needsOnlineMetadata(app, hasValidIcon: hasValidIcon(app))
    }

    private func needsOnlineMetadata(
        _ app: AppEntry,
        hasValidIcon: Bool
    ) -> Bool {
        !hasValidIcon
            || app.homepage == nil
            || app.downloadURL == nil
            || (app.githubURL != nil && !app.customizations.links)
            || AppMetadataEnricher.needsDescriptionExpansion(app.details)
    }

    private func runFastOnlineEnrichment(
        _ candidates: [AppEntry],
        concurrency: Int,
        total: Int,
        recordMisses: Bool
    ) async {
        var completed = 0
        var nextIndex = 0
        await withTaskGroup(of: FastOnlineResult.self) { group in
            for _ in 0..<max(1, concurrency) where nextIndex < candidates.count {
                let app = candidates[nextIndex]
                nextIndex += 1
                await MainActor.run {
                    markOnlineLookupStatus(.running, for: app.id)
                }
                group.addTask {
                    await OnlineEnrichmentLookup.fastResult(for: app)
                }
            }
            while let result = await group.next() {
                await waitIfEnrichmentPaused()
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                let changed = applyFastResult(result)
                completed += 1
                updateOnlineLookupStatus(
                    for: result.appID,
                    changed: changed,
                    recordMiss: recordMisses
                )
                enrichmentProgress = "Schnelle Suche \(completed) / \(total)"
                persistEnrichmentProgressIfNeeded()
                if nextIndex < candidates.count {
                    let app = candidates[nextIndex]
                    nextIndex += 1
                    await MainActor.run {
                        markOnlineLookupStatus(.running, for: app.id)
                    }
                    group.addTask {
                        await OnlineEnrichmentLookup.fastResult(for: app)
                    }
                }
            }
        }
    }

    private func runSlowOnlineEnrichment(
        _ candidates: [AppEntry],
        concurrency: Int,
        completedOffset: Int,
        total: Int
    ) async {
        var completed = completedOffset
        var nextIndex = 0
        await withTaskGroup(of: SlowOnlineResult.self) { group in
            for _ in 0..<max(1, concurrency) where nextIndex < candidates.count {
                let app = candidates[nextIndex]
                nextIndex += 1
                await MainActor.run {
                    markOnlineLookupStatus(.running, for: app.id)
                }
                group.addTask {
                    await OnlineEnrichmentLookup.slowResult(for: app)
                }
            }
            while let result = await group.next() {
                await waitIfEnrichmentPaused()
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                let changed = applySlowResult(result)
                completed += 1
                updateOnlineLookupStatus(
                    for: result.appID,
                    changed: changed,
                    recordMiss: true
                )
                enrichmentProgress = "Erweiterte Suche \(completed) / \(total)"
                persistEnrichmentProgressIfNeeded()
                if nextIndex < candidates.count {
                    let app = candidates[nextIndex]
                    nextIndex += 1
                    await MainActor.run {
                        markOnlineLookupStatus(.running, for: app.id)
                    }
                    group.addTask {
                        await OnlineEnrichmentLookup.slowResult(for: app)
                    }
                }
            }
        }
    }

    private func waitIfEnrichmentPaused() async {
        while isEnrichmentPaused && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    private func markOnlineLookupStatus(
        _ status: OnlineLookupStatus,
        for appID: AppEntry.ID
    ) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        apps[index].onlineLookupStatus = status
    }

    private func updateOnlineLookupStatus(
        for appID: AppEntry.ID,
        changed: Bool,
        recordMiss: Bool
    ) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        if changed {
            apps[index].onlineLookupStatus = hasCompleteOnlineMetadata(apps[index])
                ? .found
                : .needsReview
            OnlineEnrichmentAttemptCache.shared.clear(apps[index])
        } else {
            apps[index].onlineLookupStatus = .failed
            if recordMiss {
                OnlineEnrichmentAttemptCache.shared.recordMiss(apps[index])
            }
        }
    }

    private func prepareForOnlineRefresh(_ appID: AppEntry.ID) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else {
            return
        }
        pruneInvalidSuggestions(at: index)
        clearMissingIconReference(at: index)
        repairIncorrectAutomaticIconProtection(at: index)
        if let iconData = iconData(for: apps[index]),
           !IconQualityInspector.isLikelyAppIcon(iconData)
        {
            IconStore.shared.delete(fileName: apps[index].iconFileName)
            apps[index].iconFileName = nil
            apps[index].iconData = nil
        }
        if let homepage = apps[index].homepage,
           !OfficialWebsiteLookup.isOfficialCandidate(homepage)
        {
            apps[index].homepage = nil
        }
        removeDuplicateAutomaticOnlineIcons()
    }

    private func clearMissingIconReference(
        at index: Int,
        isKnownMissing: Bool = false
    ) {
        guard apps[index].iconFileName != nil,
              apps[index].iconData == nil,
              isKnownMissing || iconData(for: apps[index]) == nil
        else {
            return
        }
        apps[index].iconFileName = nil
        if apps[index].customizations.icon {
            var customizations = apps[index].customizations
            customizations.icon = false
            apps[index].userCustomizations = customizations
        }
    }

    private func hasCompleteOnlineMetadata(_ app: AppEntry) -> Bool {
        hasCompleteOnlineMetadata(app, hasValidIcon: hasValidIcon(app))
    }

    private func hasCompleteOnlineMetadata(
        _ app: AppEntry,
        hasValidIcon: Bool
    ) -> Bool {
        hasValidIcon
            && app.homepage != nil
            && app.downloadURL != nil
            && !AppMetadataEnricher.needsDescriptionExpansion(app.details)
    }

    private func githubMetadata(
        for app: AppEntry
    ) async -> GitHubRepositoryLookup.Metadata? {
        if let sourceURL = app.githubURL ?? app.homepage,
           let metadata = await GitHubRepositoryLookup.shared.metadata(
                for: sourceURL,
                category: app.category,
                subcategory: app.subcategory,
                needsIcon: shouldReplaceIcon(in: app)
           )
        {
            return metadata
        }
        return await GitHubRepositoryLookup.shared.metadata(
            for: app,
            needsIcon: shouldReplaceIcon(in: app)
        )
    }
}
