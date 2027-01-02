import Foundation

extension CatalogStore {
    var filteredApps: [AppEntry] {
        apps.filter { app in
            let hasSearch = !searchText.normalizedForCatalogSearch.isEmpty
            let matchesCategory = hasSearch
                || selectedCategory == nil
                || (
                    selectedCategory == Self.needsReviewFilter
                        ? app.reviewStatus == .needsReview
                        : matchesSelectedCategory(app)
                )
            return matchesCategory && (!hasSearch || app.matchesSearch(searchText))
        }
    }

    var categories: [(name: String, count: Int)] {
        Dictionary(grouping: apps, by: \.category)
            .map { ($0.key, $0.value.count) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var selectedApp: AppEntry? {
        apps.first { $0.id == selectedAppID }
    }

    var needsReviewCount: Int {
        apps.filter { $0.reviewStatus == .needsReview }.count
    }

    var websitePromptExclusions: [AppEntry] {
        let policy = excludedScanAreaPolicy()
        return apps.filter {
            $0.suppressesWebsitePrompt
                && !hasLocalFileInExcludedScanArea($0, policy: policy)
        }
            .sorted(by: Self.sortApps)
    }

    var appsNeedingWebsiteReview: [AppEntry] {
        let policy = excludedScanAreaPolicy()
        return apps.filter { app in
            app.homepage == nil
                && !app.suppressesWebsitePrompt
                && !hasLocalFileInExcludedScanArea(app, policy: policy)
                && needsWebsiteReview(app)
        }
        .sorted(by: Self.sortApps)
    }

    var selectedCollectionTitle: String {
        guard let selectedCategory else {
            return AppLocalization.text("Alle Apps")
        }
        if selectedCategory == Self.needsReviewFilter {
            return AppLocalization.text("Zu prüfen")
        }
        if let selection = Self.decodeSubcategoryFilter(selectedCategory) {
            return selection.subcategory
        }
        if let tag = Self.decodeTagFilter(selectedCategory) {
            return "#\(tag)"
        }
        return selectedCategory
    }

    func folderTree(for category: String) -> [FolderNode] {
        let pathsByApp = apps
            .filter { $0.category == category }
            .map { ($0.id, folderPaths(for: $0)) }
        let paths = Set(pathsByApp.flatMap(\.1))
        let topLevel = paths.filter { !$0.contains("/") }
        return topLevel
            .map { makeFolderNode(path: $0, paths: paths, pathsByApp: pathsByApp) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func subcategoryFilter(category: String, subcategory: String) -> String {
        "\(subcategoryFilterPrefix)\(category)\u{1F}\(subcategory)"
    }

    static func tagFilter(_ tag: String) -> String {
        "\(tagFilterPrefix)\(tag)"
    }

    private static func decodeSubcategoryFilter(
        _ value: String
    ) -> (category: String, subcategory: String)? {
        guard value.hasPrefix(subcategoryFilterPrefix) else {
            return nil
        }
        let components = value
            .dropFirst(subcategoryFilterPrefix.count)
            .split(separator: "\u{1F}", maxSplits: 1)
            .map(String.init)
        guard components.count == 2 else {
            return nil
        }
        return (components[0], components[1])
    }

    static func decodeTagFilter(_ value: String) -> String? {
        guard value.hasPrefix(tagFilterPrefix) else {
            return nil
        }
        let tag = String(value.dropFirst(tagFilterPrefix.count))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return tag.isEmpty ? nil : tag
    }

    private func matchesSelectedCategory(_ app: AppEntry) -> Bool {
        guard let selectedCategory else {
            return true
        }
        if let selection = Self.decodeSubcategoryFilter(selectedCategory) {
            return app.category == selection.category
                && folderPaths(for: app).contains {
                    $0 == selection.subcategory
                        || $0.hasPrefix(selection.subcategory + "/")
                }
        }
        if let tag = Self.decodeTagFilter(selectedCategory) {
            let normalizedTag = tag.normalizedForCatalogSearch
            return app.tags.contains {
                $0.normalizedForCatalogSearch == normalizedTag
            }
        }
        return app.category == selectedCategory
    }

    var tags: [(name: String, count: Int)] {
        Dictionary(
            grouping: apps.flatMap(\.tags),
            by: { $0.normalizedForCatalogSearch }
        )
        .compactMap { _, values in
            values.first.map { ($0, values.count) }
        }
        .sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    var statistics: CatalogStatistics {
        CatalogStatistics(
            totalApps: apps.count,
            appsPerCategory: Dictionary(grouping: apps, by: \.category)
                .map { ($0.key, $0.value.count) }
                .sorted {
                    if $0.1 == $1.1 {
                        return $0.0.localizedStandardCompare($1.0)
                            == .orderedAscending
                    }
                    return $0.1 > $1.1
                },
            totalSizeInBytes: apps.reduce(0) {
                $0 + $1.totalSizeInBytes
            },
            appsWithoutDescription: apps.filter {
                $0.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && $0.details.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ).isEmpty
            }.count,
            appsWithoutIcon: apps.filter { !hasValidIcon($0) }.count,
            appsWithoutHomepage: apps.filter { $0.homepage == nil }.count,
            appsWithLicenseData: apps.filter {
                licenseStorage.hasRecord(for: $0.id)
            }.count
        )
    }

    private func folderPaths(for app: AppEntry) -> Set<String> {
        var paths = Set<String>()
        for file in app.files {
            let components = file.relativePath.split(separator: "/").map(String.init)
            guard components.first == app.category, components.count > 2 else {
                continue
            }
            let folders = Array(components.dropFirst().dropLast())
            addFolderHierarchy(folders.joined(separator: "/"), to: &paths)
        }
        return paths
    }

    private func addFolderHierarchy(
        _ path: String,
        to paths: inout Set<String>
    ) {
        let folders = path.split(separator: "/").map(String.init)
        guard !folders.isEmpty else {
            return
        }
        for depth in 1...folders.count {
            paths.insert(folders.prefix(depth).joined(separator: "/"))
        }
    }

    private func makeFolderNode(
        path: String,
        paths: Set<String>,
        pathsByApp: [(AppEntry.ID, Set<String>)]
    ) -> FolderNode {
        let childPrefix = path + "/"
        let children = paths.filter {
            $0.hasPrefix(childPrefix)
                && !$0.dropFirst(childPrefix.count).contains("/")
        }
        .map {
            makeFolderNode(path: $0, paths: paths, pathsByApp: pathsByApp)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let count = pathsByApp.filter { _, appPaths in
            appPaths.contains {
                $0 == path || $0.hasPrefix(childPrefix)
            }
        }.count
        return FolderNode(
            name: path.split(separator: "/").last.map(String.init) ?? path,
            path: path,
            count: count,
            children: children
        )
    }
}
