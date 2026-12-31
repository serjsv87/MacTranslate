import Foundation
import AppKit

public struct GitHubReleaseInfo: Sendable {
    public let tagName: String
    public let htmlUrl: String
    public let downloadUrl: String?
    public let assetName: String?
    public let name: String
    public let body: String
}

@MainActor
public final class UpdateChecker: Sendable {
    public static let shared = UpdateChecker()
    
    public static let currentVersion: String = {
        if let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !ver.isEmpty {
            return ver
        }
        return "1.0.6"
    }()
    
    private let repoOwner = "serjsv87"
    private let repoName = "MacTranslate"
    private let lastCheckKey = "com.mactranslate.lastUpdateCheckTimestamp"
    private var isChecking = false
    
    private init() {}
    
    /// Checks for a newer GitHub release/build. If `force` is false, runs at most once every 24 hours.
    public func checkForUpdates(force: Bool = false, showUpToDateAlert: Bool = false) {
        let defaults = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        let lastCheck = defaults.double(forKey: lastCheckKey)
        let oneDay: TimeInterval = 24 * 60 * 60
        
        if !force && (now - lastCheck < oneDay) {
            return
        }
        
        if isChecking {
            return
        }
        isChecking = true
        
        let owner = repoOwner
        let repo = repoName
        let currentVer = Self.currentVersion
        
        Task {
            defer {
                Task { @MainActor in
                    self.isChecking = false
                }
            }
            
            let result = await Self.fetchLatestGitHubRelease(owner: owner, repo: repo, currentVersion: currentVer)
            
            switch result {
            case .success(let releaseInfo):
                defaults.set(now, forKey: self.lastCheckKey)
                await MainActor.run {
                    self.handleReleaseResult(releaseInfo, showUpToDateAlert: showUpToDateAlert)
                }
            case .failure(let error):
                if showUpToDateAlert {
                    await MainActor.run {
                        self.showCheckFailedAlert(details: error.localizedDescription)
                    }
                }
            }
        }
    }
    
    // MARK: - GitHub Release / Build Fetching
    
    private enum FetchError: LocalizedError {
        case httpError(Int)
        case noReleasesFound
        case network(Error)
        
        var errorDescription: String? {
            switch self {
            case .httpError(let code): return "GitHub HTTP \(code)"
            case .noReleasesFound: return "No published releases found on GitHub"
            case .network(let err): return err.localizedDescription
            }
        }
    }
    
    nonisolated private static func makeURL(host: String, path: String, queryItems: [URLQueryItem]? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = queryItems
        return components.url
    }
    
    nonisolated private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.timeoutIntervalForRequest = 10.0
        config.timeoutIntervalForResource = 15.0
        return URLSession(configuration: config)
    }
    
    nonisolated private static func apiRequest(url: URL, currentVersion: String) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10.0)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MacTranslate-App/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        return request
    }
    
    private nonisolated static func parseReleaseJSON(_ json: [String: Any]) -> GitHubReleaseInfo? {
        guard let tagName = json["tag_name"] as? String,
              let htmlUrl = json["html_url"] as? String else {
            return nil
        }
        let releaseName = (json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = (json["body"] as? String) ?? ""
        
        var dmgUrl: String?
        var dmgName: String?
        var zipUrl: String?
        var zipName: String?
        
        if let assets = json["assets"] as? [[String: Any]] {
            for asset in assets {
                guard let name = asset["name"] as? String,
                      let dl = asset["browser_download_url"] as? String else { continue }
                let lower = name.lowercased()
                if lower.hasSuffix(".dmg") && dmgUrl == nil {
                    dmgUrl = dl
                    dmgName = name
                } else if lower.hasSuffix(".zip") && zipUrl == nil {
                    zipUrl = dl
                    zipName = name
                }
            }
        }
        
        return GitHubReleaseInfo(
            tagName: tagName,
            htmlUrl: htmlUrl,
            downloadUrl: dmgUrl ?? zipUrl,
            assetName: dmgName ?? zipName,
            name: (releaseName?.isEmpty == false) ? releaseName! : tagName,
            body: body
        )
    }
    
    nonisolated private static func fetchLatestGitHubRelease(
        owner: String,
        repo: String,
        currentVersion: String
    ) async -> Result<GitHubReleaseInfo, FetchError> {
        let session = makeSession()
        defer { session.finishTasksAndInvalidate() }
        
        var lastStatusCode: Int?
        
        // 1. Primary: GitHub Releases /latest (includes DMG/ZIP build assets)
        if let latestUrl = makeURL(host: "api.github.com", path: "/repos/\(owner)/\(repo)/releases/latest") {
            do {
                let (data, response) = try await session.data(for: apiRequest(url: latestUrl, currentVersion: currentVersion))
                if let http = response as? HTTPURLResponse {
                    lastStatusCode = http.statusCode
                    if http.statusCode == 200,
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let release = parseReleaseJSON(json) {
                        return .success(release)
                    }
                }
            } catch {
                return .failure(.network(error))
            }
        }
        
        // 2. Fallback: GitHub Releases list (handles prereleases or releases not marked 'latest')
        if let listUrl = makeURL(
            host: "api.github.com",
            path: "/repos/\(owner)/\(repo)/releases",
            queryItems: [URLQueryItem(name: "per_page", value: "10")]
        ) {
            if let (data, response) = try? await session.data(for: apiRequest(url: listUrl, currentVersion: currentVersion)),
               let http = response as? HTTPURLResponse,
               http.statusCode == 200,
               let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                let nonDrafts = items.filter { ($0["draft"] as? Bool) != true }
                if let best = nonDrafts.compactMap(parseReleaseJSON).first {
                    return .success(best)
                }
            }
        }
        
        // 3. Fallback: GitHub web /releases/latest redirect (bypasses REST API 403 rate limits)
        if let webUrl = makeURL(host: "github.com", path: "/\(owner)/\(repo)/releases/latest") {
            var webReq = URLRequest(url: webUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10.0)
            webReq.setValue("MacTranslate-App/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            if let (_, response) = try? await session.data(for: webReq),
               let finalUrl = response.url?.absoluteString,
               finalUrl.contains("/releases/tag/") {
                let tag = finalUrl.components(separatedBy: "/releases/tag/").last?.components(separatedBy: "?").first ?? ""
                if !tag.isEmpty {
                    let dmgDirect = makeURL(host: "github.com", path: "/\(owner)/\(repo)/releases/download/\(tag)/MacTranslate.dmg")?.absoluteString
                    return .success(GitHubReleaseInfo(
                        tagName: tag,
                        htmlUrl: finalUrl,
                        downloadUrl: dmgDirect,
                        assetName: "MacTranslate.dmg",
                        name: "MacTranslate \(tag)",
                        body: ""
                    ))
                }
            }
        }
        
        // 4. Fallback: GitHub Tags API (if tags exist without a Release object)
        if let tagsUrl = makeURL(
            host: "api.github.com",
            path: "/repos/\(owner)/\(repo)/tags",
            queryItems: [URLQueryItem(name: "per_page", value: "10")]
        ) {
            if let (data, response) = try? await session.data(for: apiRequest(url: tagsUrl, currentVersion: currentVersion)),
               let http = response as? HTTPURLResponse,
               http.statusCode == 200,
               let tags = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
               let firstTag = tags.compactMap({ $0["name"] as? String }).first(where: { parseSemver($0) != nil }) {
                let tagPage = makeURL(host: "github.com", path: "/\(owner)/\(repo)/releases/tag/\(firstTag)")?.absoluteString ?? ""
                return .success(GitHubReleaseInfo(
                    tagName: firstTag,
                    htmlUrl: tagPage,
                    downloadUrl: nil,
                    assetName: nil,
                    name: "MacTranslate \(firstTag)",
                    body: ""
                ))
            }
        }
        
        if let code = lastStatusCode, code != 200 && code != 404 {
            return .failure(.httpError(code))
        }
        return .failure(.noReleasesFound)
    }
    
    // MARK: - Alerts
    
    private func presentAlert(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate()
        alert.window.level = .floating
        return alert.runModal()
    }
    
    private func showCheckFailedAlert(details: String?) {
        let alert = NSAlert()
        alert.messageText = L10n("update.check_failed_title")
        if let details, !details.isEmpty {
            alert.informativeText = "\(L10n("update.check_failed_desc"))\n\n(\(details))"
        } else {
            alert.informativeText = L10n("update.check_failed_desc")
        }
        alert.addButton(withTitle: "OK")
        _ = presentAlert(alert)
    }
    
    private func handleReleaseResult(_ release: GitHubReleaseInfo, showUpToDateAlert: Bool) {
        let latestVersion = Self.normalizedSemverString(from: release.tagName) ?? release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let current = Self.normalizedSemverString(from: Self.currentVersion) ?? Self.currentVersion.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        
        if isVersion(latestVersion, newerThan: current) {
            promptUpdateAvailable(release: release, currentVersion: current)
        } else if showUpToDateAlert {
            let alert = NSAlert()
            alert.messageText = L10n("update.up_to_date_title")
            alert.informativeText = "\(L10n("update.up_to_date_desc"))\n\nv\(current) (GitHub: \(release.tagName))"
            alert.addButton(withTitle: "OK")
            _ = presentAlert(alert)
        }
    }
    
    private func promptUpdateAvailable(release: GitHubReleaseInfo, currentVersion: String) {
        let alert = NSAlert()
        alert.messageText = "\(L10n("update.new_version_title")) (\(release.tagName))"
        var info = "\(L10n("update.new_version_desc"))\n\nv\(currentVersion) → \(release.tagName)\n\(release.name)"
        if let asset = release.assetName {
            info += "\n(\(asset))"
        }
        alert.informativeText = info
        alert.addButton(withTitle: L10n("update.btn_download"))
        if release.downloadUrl != nil {
            alert.addButton(withTitle: "GitHub")
        }
        alert.addButton(withTitle: L10n("update.btn_later"))
        
        let response = presentAlert(alert)
        if response == .alertFirstButtonReturn {
            let target = release.downloadUrl ?? release.htmlUrl
            if let url = URL(string: target) {
                NSWorkspace.shared.open(url)
            }
        } else if release.downloadUrl != nil && response == .alertSecondButtonReturn {
            if let url = URL(string: release.htmlUrl) {
                NSWorkspace.shared.open(url)
            }
        }
    }
    
    // MARK: - Semver Comparison
    
    /// Extracts a strict semantic version (`major.minor` or `major.minor.patch`) from tags like `v1.0.5` or `1.0.4-1-gf2f0bda`.
    /// Returns `nil` for bare git commit hashes (e.g. `1346628` or `f2f0bda`).
    nonisolated public static func parseSemver(_ raw: String) -> [Int]? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let base = trimmed.split(separator: "-", maxSplits: 1).first.map(String.init) ?? trimmed
        let components = base.split(separator: ".")
        guard components.count >= 2 else { return nil }
        var nums: [Int] = []
        nums.reserveCapacity(components.count)
        for comp in components {
            guard let n = Int(comp), n >= 0 else { return nil }
            nums.append(n)
        }
        return nums
    }
    
    nonisolated public static func normalizedSemverString(from raw: String) -> String? {
        guard let parts = parseSemver(raw) else { return nil }
        return parts.map(String.init).joined(separator: ".")
    }
    
    public func isVersion(_ v1: String, newerThan v2: String) -> Bool {
        guard let parts1 = Self.parseSemver(v1) else {
            return false
        }
        guard let parts2 = Self.parseSemver(v2) else {
            // Current build version is not valid semver (e.g. raw git hash from shallow clone);
            // treat a valid remote release tag as newer so users can upgrade out of broken builds.
            return true
        }
        let maxCount = max(parts1.count, parts2.count)
        
        for i in 0..<maxCount {
            let p1 = i < parts1.count ? parts1[i] : 0
            let p2 = i < parts2.count ? parts2[i] : 0
            if p1 > p2 { return true }
            if p1 < p2 { return false }
        }
        return false
    }
}
