import CryptoKit
import Foundation

extension CatalogStore {
    func shouldReplaceIcon(in app: AppEntry) -> Bool {
        if app.iconOrigin == .iTunes {
            return false
        }
        guard let iconData = iconData(for: app),
              IconQualityInspector.isLikelyAppIcon(iconData)
        else {
            return true
        }
        guard !app.customizations.icon, app.iconOrigin != .manual else {
            return false
        }
        return false
    }

    func isAcceptableAutomaticOnlineIcon(
        _ candidateIconData: Data,
        for app: AppEntry
    ) -> Bool {
        guard IconQualityInspector.isLikelyOnlineAppIcon(candidateIconData) else {
            return false
        }
        return !hasDuplicateAutomaticOnlineIcon(candidateIconData, for: app)
    }

    private func hasDuplicateAutomaticOnlineIcon(
        _ candidateIconData: Data,
        for app: AppEntry
    ) -> Bool {
        let fingerprint = iconFingerprint(for: candidateIconData)
        let normalizedName = normalizedIconOwnerName(app.name)
        return apps.contains { other in
            guard other.id != app.id,
                  isAutomaticOnlineIcon(other),
                  normalizedIconOwnerName(other.name) != normalizedName,
                  !sharesConfirmedHomepageFamily(app, other),
                  let otherIconData = iconData(for: other)
            else {
                return false
            }
            return iconFingerprint(for: otherIconData) == fingerprint
        }
    }

    func removeDuplicateAutomaticOnlineIcons() {
        let grouped = Dictionary(grouping: apps.indices) { index in
            iconData(for: apps[index]).map(iconFingerprint)
        }
        for (fingerprint, indices) in grouped {
            guard fingerprint != nil else {
                continue
            }
            let onlineIndices = indices.filter {
                isAutomaticOnlineIcon(apps[$0])
            }
            let distinctNames = Set(
                onlineIndices.map {
                    normalizedIconOwnerName(apps[$0].name)
                }
            )
            let distinctFamilies = Set(
                onlineIndices.map {
                    iconFamilyKey(for: apps[$0])
                }
            )
            guard onlineIndices.count > 1,
                  distinctNames.count > 1,
                  distinctFamilies.count > 1
            else {
                continue
            }
            for index in onlineIndices {
                IconStore.shared.delete(fileName: apps[index].iconFileName)
                apps[index].iconFileName = nil
                apps[index].iconData = nil
                apps[index].iconOrigin = nil
            }
        }
    }

    private func isAutomaticOnlineIcon(_ app: AppEntry) -> Bool {
        app.iconOrigin == .website
            || app.iconOrigin == .github
            || app.iconOrigin == .iTunes
    }

    private func iconFingerprint(for data: Data) -> String {
        SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private func normalizedIconOwnerName(_ name: String) -> String {
        name
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private func sharesConfirmedHomepageFamily(
        _ lhs: AppEntry,
        _ rhs: AppEntry
    ) -> Bool {
        iconFamilyKey(for: lhs) == iconFamilyKey(for: rhs)
    }

    private func iconFamilyKey(for app: AppEntry) -> String {
        guard let homepage = app.homepage,
              let host = normalizedHomepageHost(homepage)
        else {
            return "name:\(normalizedIconOwnerName(app.name))"
        }
        return "homepage:\(host)"
    }

    private func normalizedHomepageHost(_ url: URL) -> String? {
        guard var host = url.host?.lowercased() else {
            return nil
        }
        if host.hasPrefix("www.") {
            host.removeFirst(4)
        }
        return host
    }

    func migrateIcons(in entries: [AppEntry]) -> [AppEntry] {
        entries.map(migrateIcon)
    }

    func migrateIcon(in app: AppEntry) -> AppEntry {
        var updated = app
        if let iconData = updated.iconData {
            if let fileName = try? IconStore.shared.save(
                iconData,
                for: updated.id
            ) {
                updated.iconFileName = fileName
            }
            updated.iconData = nil
        }
        updated.files = updated.files.map { $0.removingIconData() }
        return updated
    }

    func iconData(for app: AppEntry) -> Data? {
        Self.iconData(for: app)
    }

    func hasValidIcon(_ app: AppEntry) -> Bool {
        guard let iconData = iconData(for: app) else {
            return false
        }
        return IconQualityInspector.isLikelyAppIcon(iconData)
    }

    nonisolated private static func iconData(for app: AppEntry) -> Data? {
        if let iconData = app.iconData {
            return iconData
        }
        guard let fileName = app.iconFileName else {
            return nil
        }
        return IconStore.shared.data(fileName: fileName, thumbnail: false)
    }

    nonisolated static func validIconIDs(
        for apps: [AppEntry]
    ) async -> Set<AppEntry.ID> {
        await Task.detached {
            Set(apps.compactMap { app in
                guard let iconData = iconData(for: app),
                      IconQualityInspector.isLikelyAppIcon(iconData)
                else {
                    return nil
                }
                return app.id
            })
        }.value
    }

    nonisolated static func iconState(
        for apps: [AppEntry]
    ) async -> (valid: Set<AppEntry.ID>, invalid: Set<AppEntry.ID>, missing: Set<AppEntry.ID>) {
        await Task.detached {
            var valid = Set<AppEntry.ID>()
            var invalid = Set<AppEntry.ID>()
            var missing = Set<AppEntry.ID>()
            for app in apps {
                guard app.iconData != nil || app.iconFileName != nil else {
                    continue
                }
                guard let iconData = iconData(for: app) else {
                    missing.insert(app.id)
                    continue
                }
                if IconQualityInspector.isLikelyAppIcon(iconData) {
                    valid.insert(app.id)
                } else {
                    invalid.insert(app.id)
                }
            }
            return (valid, invalid, missing)
        }.value
    }
}
