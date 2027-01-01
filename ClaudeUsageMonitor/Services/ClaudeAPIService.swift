import Foundation
import Combine
import WebKit
import os

// ─────────────────────────────────────────────────────────────────────────────
// ClaudeAPIService — replaces WebScrapingService.
// Fetches usage data directly from the Claude.ai API using URLSession.
// Auth: sessionKey cookie (extracted by LoginWindowController after OAuth login).
// ─────────────────────────────────────────────────────────────────────────────

final class ClaudeAPIService: ObservableObject {
    static let shared = ClaudeAPIService()

    @Published var usageData: UsageData?
    @Published var isLoading  = false {
        didSet {
            // An organization picked while a request was in flight: apply it now.
            if !isLoading, let id = pendingOrgId {
                DispatchQueue.main.async { self.selectOrganization(id) }
            }
        }
    }
    @Published var needsLogin = false
    @Published var errorMessage: String?

    struct Organization {
        let id: String
        let name: String
    }

    /// The account's organizations, for the menu's Organization submenu.
    @Published private(set) var organizations: [Organization] = []

    func title(of org: Organization) -> String {
        // Same name twice: add the end of the ID so they can be told apart
        let isDuplicate = organizations.filter { $0.name == org.name }.count > 1
        return isDuplicate ? "\(org.name) (…\(org.id.suffix(4)))" : org.name
    }

    /// The organization whose usage is shown.
    var currentOrgId: String? { orgId }

    var onLoginSuccess: (() -> Void)?

    private let baseURL = "https://claude.ai/api"
    private let urlSession: URLSession

    /// Diagnostics for issue reports. Logs status codes and org choice only —
    /// never the session key or cookies. View with:
    ///   log stream --predicate 'subsystem == "ClaudeUsageMonitor"' --info
    private let log = Logger(subsystem: "ClaudeUsageMonitor", category: "API")

    // MARK: - Persisted credentials

    private let keyStore = SessionKeyStore()

    /// Read from the store once at launch, then kept in memory.
    var sessionKey: String? {
        didSet {
            // A new login may belong to a different account: drop the cached
            // organization so it is resolved again for this key.
            if oldValue != sessionKey {
                orgId = nil
                organizations = []
                chosenOrgFellBack = false
            }
            if let sessionKey {
                if keyStore.save(sessionKey) {
                    Self.removeLoginWindowCopies()
                    // Again once WebKit has finished writing the sign-in page.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                        if self?.sessionKey == sessionKey { Self.removeLoginWindowCopies() }
                    }
                }
            } else {
                keyStore.remove()
            }
        }
    }

    /// The login window's cookie file holds the same key unencrypted, in
    /// `sessionKey` and in `sessionKeyV3`, and its page cache can hold the response
    /// that set them. The app doesn't need those copies once the key is in the
    /// Keychain.
    private static func removeLoginWindowCopies() {
        let dataStore = WKWebsiteDataStore.default()
        dataStore.removeData(ofTypes: [WKWebsiteDataTypeDiskCache], modifiedSince: .distantPast) {}
        // Without a web view the cookie list is empty until WebKit's network
        // process runs. Fetching the data records starts it.
        dataStore.fetchDataRecords(ofTypes: [WKWebsiteDataTypeCookies]) { _ in
            let cookieStore = dataStore.httpCookieStore
            cookieStore.getAllCookies { cookies in
                for cookie in cookies where cookie.name.hasPrefix("sessionKey") { cookieStore.delete(cookie) }
            }
        }
    }

    /// Versions up to v2.4.0 let URLSession cache requests on disk, with the
    /// session key in their headers. Must run before anything opens the cache.
    private static func removeDiskCache() {
        guard let id = Bundle.main.bundleIdentifier,
              let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return }
        for file in ["Cache.db", "Cache.db-wal", "Cache.db-shm", "fsCachedData"] {
            try? FileManager.default.removeItem(at: caches.appendingPathComponent(id).appendingPathComponent(file))
        }
    }

    private var orgId: String? {
        get { UserDefaults.standard.string(forKey: "claudeOrgId") }
        set { UserDefaults.standard.set(newValue, forKey: "claudeOrgId") }
    }

    /// The organization the user picked in the menu. Unlike `orgId` it survives
    /// a new login, so the pick is tried first when the org is resolved again.
    private var chosenOrgId: String? {
        get { UserDefaults.standard.string(forKey: "claudeChosenOrgId") }
        set { UserDefaults.standard.set(newValue, forKey: "claudeChosenOrgId") }
    }

    /// Picked while a request was in flight; applied when it finishes.
    private var pendingOrgId: String?

    /// The chosen organization was tried and refused, so another one's usage is
    /// shown. `chosenOrgId` is kept: it is tried again at launch and by `retry`.
    private var chosenOrgFellBack = false

    /// The organization `usageData` belongs to.
    private var usageDataOrgId: String?

    private init() {
        Self.removeDiskCache()
        let config = URLSessionConfiguration.ephemeral   // writes nothing to disk
        config.httpCookieAcceptPolicy = .never    // we manage cookies manually via header
        config.httpShouldSetCookies   = false
        self.urlSession = URLSession(configuration: config)

        let stored = keyStore.load()
        sessionKey = stored.key   // didSet doesn't run during init
        if stored.inKeychain { Self.removeLoginWindowCopies() }
    }

    // MARK: - Public API

    func initialLoad() {
        // The chosen organization fell back to another one in an earlier session,
        // maybe only for a moment: resolve again, which tries it first.
        if let chosenOrgId, chosenOrgId != orgId { orgId = nil }
        refresh()
    }

    /// The error banner's Retry button. After a fallback it tries the chosen
    /// organization again; a plain refresh would stay on the other one.
    func retry() {
        guard !isLoading else { return }
        if chosenOrgFellBack { orgId = nil }
        refresh()
    }

    func refresh() {
        guard !isLoading else { return }
        guard let key = sessionKey, !key.isEmpty else {
            DispatchQueue.main.async { self.needsLogin = true }
            return
        }
        isLoading = true

        if let existingOrgId = orgId {
            fetchUsage(sessionKey: key, candidates: [existingOrgId], fromCache: true)
        } else {
            resolveOrganization(sessionKey: key)
        }
    }

    /// Shows this organization's usage from now on. If it turns out to have
    /// none, `fetchUsage` falls back to another organization and says so.
    func selectOrganization(_ id: String) {
        guard !isLoading else { pendingOrgId = id; return }
        pendingOrgId = nil
        chosenOrgId  = id
        if chosenOrgFellBack {
            chosenOrgFellBack = false
            errorMessage = nil    // the fallback message is about the previous choice
        }
        guard id != orgId else { return }
        orgId        = id
        usageData    = nil    // never show one organization's numbers under another
        errorMessage = nil
        refresh()
    }

    /// Looks up the account's organizations and tries them in order of how
    /// likely they are to be the claude.ai chat org, until one returns usage.
    private func resolveOrganization(sessionKey key: String) {
        fetchOrgCandidates(sessionKey: key) { [weak self] candidates, failure in
            guard let self else { return }
            if candidates.isEmpty {
                DispatchQueue.main.async {
                    self.isLoading = false
                    if let failure { self.errorMessage = failure }
                }
                return
            }
            DispatchQueue.main.async {
                self.fetchUsage(sessionKey: key, candidates: candidates, fromCache: false)
            }
        }
    }

    // MARK: - Routine run budget (separate fetch, non-blocking)

    func refreshRoutineBudget() {
        guard let key = sessionKey, !key.isEmpty,
              let id = orgId else { return }
        fetchRoutineBudget(sessionKey: key, orgId: id)
    }

    // MARK: - Request builder

    private func makeRequest(path: String, sessionKey: String) -> URLRequest {
        var req = URLRequest(url: URL(string: "\(baseURL)\(path)")!)
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("sessionKey=\(sessionKey)", forHTTPHeaderField: "Cookie")
        req.setValue("https://claude.ai/settings/usage", forHTTPHeaderField: "Referer")
        req.setValue("https://claude.ai", forHTTPHeaderField: "Origin")
        req.setValue("empty",       forHTTPHeaderField: "Sec-Fetch-Dest")
        req.setValue("cors",        forHTTPHeaderField: "Sec-Fetch-Mode")
        req.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")
        req.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
            "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        return req
    }

    // MARK: - Network calls

    /// Returns organization IDs ordered best-first, or an error message.
    ///
    /// Accounts can belong to several organizations (personal + team, or an
    /// API-only org). Taking `orgs.first` could pick one with no claude.ai usage,
    /// which showed up as an empty panel (issue #6). Orgs listing the "chat"
    /// capability are tried first. That field name is inferred from the API, not
    /// documented, so `fetchUsage` still verifies each candidate and falls back
    /// to the next one.
    private func fetchOrgCandidates(
        sessionKey: String,
        completion: @escaping (_ candidates: [String], _ error: String?) -> Void
    ) {
        let req = makeRequest(path: "/organizations", sessionKey: sessionKey)
        urlSession.dataTask(with: req) { [weak self] data, response, error in
            guard let self else { return }
            let status = (response as? HTTPURLResponse)?.statusCode
            self.log.info("GET /organizations → \(status.map(String.init) ?? "no response", privacy: .public)")

            if status == 401 || status == 403 {
                DispatchQueue.main.async { self.logOut(rejectedKey: sessionKey) }
                completion([], nil)
                return
            }
            if let error {
                completion([], error.localizedDescription)
                return
            }
            guard let status, status == 200 else {
                completion([], Self.httpErrorMessage(status: status))
                return
            }
            guard let data,
                  let orgs = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  !orgs.isEmpty
            else {
                completion([], "No organization found for this account")
                return
            }

            self.publishOrganizations(orgs, sessionKey: sessionKey)

            let withIds: [(id: String, chat: Bool)] = orgs.compactMap { org in
                guard let id = (org["uuid"] as? String) ?? (org["id"] as? String) else { return nil }
                let caps = org["capabilities"] as? [String] ?? []
                return (id, caps.contains("chat"))
            }
            // Stable order: chat-capable orgs first, otherwise as the API lists them.
            var ordered = withIds.filter { $0.chat } + withIds.filter { !$0.chat }
            // The user's own pick beats the guess.
            if let chosen = self.chosenOrgId, let i = ordered.firstIndex(where: { $0.id == chosen }) {
                ordered.insert(ordered.remove(at: i), at: 0)
            }
            self.log.info("organizations: \(orgs.count, privacy: .public) total, \(withIds.filter { $0.chat }.count, privacy: .public) with chat capability")
            completion(ordered.map(\.id), ordered.isEmpty ? "No organization found for this account" : nil)
        }.resume()
    }

    private func publishOrganizations(_ orgs: [[String: Any]], sessionKey: String) {
        let list: [Organization] = orgs.compactMap { org in
            guard let id = (org["uuid"] as? String) ?? (org["id"] as? String) else { return nil }
            return Organization(id: id, name: (org["name"] as? String) ?? id)
        }
        DispatchQueue.main.async {
            // A late response must not fill the menu with a previous account's list.
            guard self.sessionKey == sessionKey else { return }
            self.organizations = list
            // The account left the chosen organization: it can't be tried again,
            // so the fallback message would stay until the next launch.
            if !list.contains(where: { $0.id == self.chosenOrgId }) { self.chosenOrgFellBack = false }
        }
    }

    /// Fills the organization list when the org came from the cache, so
    /// `/organizations` wasn't requested this launch. Menu only: a failure is
    /// ignored, and the list is requested again after each refresh until it loads.
    private func loadOrganizationList(sessionKey: String) {
        let req = makeRequest(path: "/organizations", sessionKey: sessionKey)
        urlSession.dataTask(with: req) { [weak self] data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200,
                  let orgs = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
            else { return }
            self?.publishOrganizations(orgs, sessionKey: sessionKey)
        }.resume()
    }

    private func fetchRoutineBudget(sessionKey: String, orgId: String) {
        var req = URLRequest(url: URL(string: "https://claude.ai/v1/code/routines/run-budget")!)
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("sessionKey=\(sessionKey)", forHTTPHeaderField: "Cookie")
        req.setValue("https://claude.ai/settings/usage", forHTTPHeaderField: "Referer")
        req.setValue("https://claude.ai", forHTTPHeaderField: "Origin")
        req.setValue("empty",       forHTTPHeaderField: "Sec-Fetch-Dest")
        req.setValue("cors",        forHTTPHeaderField: "Sec-Fetch-Mode")
        req.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")
        req.setValue("2023-06-01",  forHTTPHeaderField: "anthropic-version")
        req.setValue("ccr-triggers-2026-01-30", forHTTPHeaderField: "anthropic-beta")
        req.setValue(orgId,         forHTTPHeaderField: "x-organization-uuid")
        req.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
            "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        urlSession.dataTask(with: req) { [weak self] data, response, _ in
            guard let self else { return }
            let http = response as? HTTPURLResponse
            guard let data, http?.statusCode == 200,
                  let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let used  = Int(body["used"]  as? String ?? "") ?? (body["used"]  as? Int ?? 0)
            let limit = Int(body["limit"] as? String ?? "") ?? (body["limit"] as? Int ?? 0)
            DispatchQueue.main.async {
                guard self.orgId == orgId else { return }   // switched meanwhile
                self.usageData?.routineRunsUsed  = used
                self.usageData?.routineRunsLimit = limit
            }
        }.resume()
    }

    /// Fetches usage for the first candidate org. Falls through to the next
    /// candidate when an org has no usage. Any status other than 200 becomes a
    /// visible error instead of being parsed as (empty) usage data.
    private func fetchUsage(sessionKey: String, candidates: [String], fromCache: Bool) {
        guard let orgId = candidates.first else { return }
        let remaining = Array(candidates.dropFirst())
        let index = fromCache ? "cached" : "candidate"
        let req = makeRequest(path: "/organizations/\(orgId)/usage", sessionKey: sessionKey)

        urlSession.dataTask(with: req) { [weak self] data, response, error in
            guard let self else { return }
            DispatchQueue.main.async {
                let status = (response as? HTTPURLResponse)?.statusCode
                self.log.info("GET usage (\(index, privacy: .public) org) → \(status.map(String.init) ?? "no response", privacy: .public)")

                // The org is wrong or gone: try the next one, or re-resolve once
                // if it was the cached org from an earlier session.
                func tryAnotherOrg() -> Bool {
                    if orgId == self.chosenOrgId { self.chosenOrgFellBack = true }
                    if !remaining.isEmpty {
                        self.fetchUsage(sessionKey: sessionKey, candidates: remaining, fromCache: false)
                        return true
                    }
                    if fromCache {
                        self.orgId = nil
                        self.resolveOrganization(sessionKey: sessionKey)
                        return true
                    }
                    return false
                }

                if let error {
                    self.isLoading = false
                    self.errorMessage = error.localizedDescription
                    return
                }

                switch status {
                case 401:
                    self.logOut(rejectedKey: sessionKey)
                    return
                case 403, 404:
                    // 403 on one org can just mean "not your chat org". When no org
                    // is left to try, /organizations has just accepted this key, so
                    // the session is fine and signing in again would not help.
                    if tryAnotherOrg() { return }
                    self.isLoading = false
                    self.errorMessage = status == 403
                        ? "Claude.ai refused access to this account's usage (HTTP 403)"
                        : "Could not find usage data for this account (HTTP 404)"
                    return
                case 200:
                    break
                default:
                    self.isLoading = false
                    self.errorMessage = Self.httpErrorMessage(status: status)
                    return
                }

                guard let data,
                      let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    self.isLoading = false
                    self.errorMessage = "Invalid API response"
                    return
                }
                // A 200 without any usage window is an org that has no claude.ai
                // usage (e.g. API-only) — not a user at 0%.
                guard body["five_hour"] != nil || body["seven_day"] != nil else {
                    self.log.info("usage response has no five_hour/seven_day keys")
                    if tryAnotherOrg() { return }
                    self.isLoading = false
                    self.errorMessage = "Claude.ai returned no usage data for this account"
                    return
                }

                self.log.info("five_hour: \(Self.describeWindow(body["five_hour"]), privacy: .public), seven_day: \(Self.describeWindow(body["seven_day"]), privacy: .public)")
                self.isLoading    = false
                self.orgId        = orgId
                if orgId == self.chosenOrgId { self.chosenOrgFellBack = false }
                // Another organization than before: nil first, so observers don't
                // continue the previous one's history.
                if self.usageDataOrgId != orgId { self.usageData = nil }
                self.usageDataOrgId = orgId
                self.usageData    = APIResponseParser.parse(body)
                self.errorMessage = self.chosenOrgFellBack ? self.fallbackMessage(shownOrgId: orgId) : nil
                self.needsLogin   = false
                if self.organizations.isEmpty { self.loadOrganizationList(sessionKey: sessionKey) }
                self.fetchRoutineBudget(sessionKey: sessionKey, orgId: orgId)
            }
        }.resume()
    }

    /// The last key the server refused. WebKit's cookie store still holds it, so
    /// the login window must not take it for a new sign-in: that closed the
    /// window, failed again and reopened it, over and over (issue #4).
    private(set) var rejectedSessionKey: String?

    private func logOut(rejectedKey: String) {
        rejectedSessionKey = rejectedKey
        isLoading  = false
        sessionKey = nil      // also clears the cached orgId
        needsLogin = true
    }

    /// Shape of a usage window for the diagnostic log (no account data).
    private static func describeWindow(_ value: Any?) -> String {
        switch value {
        case nil:                     return "absent"
        case is NSNull:               return "null"
        case let w as [String: Any]:  return "utilization=\(w["utilization"] ?? "nil"), resets_at=\(w["resets_at"] is String ? "set" : "nil")"
        default:                      return "unexpected type"
        }
    }

    /// Shown next to another organization's numbers when the chosen one was refused.
    private func fallbackMessage(shownOrgId: String) -> String {
        func quotedTitle(_ id: String?) -> String? {
            organizations.first { $0.id == id }.map { "“\(title(of: $0))”" }
        }
        let chosen = quotedTitle(chosenOrgId) ?? "the chosen organization"
        let shown  = quotedTitle(shownOrgId) ?? "another organization"
        return "Could not load usage for \(chosen). Showing \(shown) instead."
    }

    /// User-facing text for a non-200 response. Existing usage data is kept, so
    /// the UI shows this next to the last good numbers.
    private static func httpErrorMessage(status: Int?) -> String {
        guard let status else { return "No response from Claude.ai" }
        switch status {
        case 429:      return "Claude.ai is rate-limiting requests (HTTP 429). Will retry on the next refresh."
        case 500...599: return "Claude.ai server error (HTTP \(status)). Will retry on the next refresh."
        default:       return "Unexpected response from Claude.ai (HTTP \(status))"
        }
    }

}

// MARK: - Response parser

private enum APIResponseParser {

    static func parse(_ body: [String: Any]) -> UsageData {
        let fiveHour    = body["five_hour"]        as? [String: Any]
        let sevenDay    = body["seven_day"]        as? [String: Any]
        let extraUsage  = body["extra_usage"]      as? [String: Any]

        // Sonnet key may vary — try most common names
        let sonnet: [String: Any]? = (body["seven_day_sonnet"]      as? [String: Any])
                                  ?? (body["sonnet"]                as? [String: Any])
                                  ?? (body["sonnet_only"]           as? [String: Any])
                                  ?? (body["seven_day_sonnet_only"] as? [String: Any])

        // Claude Design — obfuscated as "omelette" in the API
        let claudeDesign: [String: Any]? = (body["seven_day_omelette"]  as? [String: Any])
                                        ?? (body["omelette_promotional"] as? [String: Any])

        let tierRaw = body["rate_limit_tier"] as? String ?? ""

        let sessionPct        = utilization(fiveHour)
        let weeklyPct         = utilization(sevenDay)
        let sonnetPct         = utilization(sonnet)
        let claudeDesignPct   = utilization(claudeDesign)

        let resetDate              = isoDate(fiveHour?["resets_at"])
        let weeklyResetDate        = isoDate(sevenDay?["resets_at"])
        let sonnetResetDate        = isoDate(sonnet?["resets_at"])
        let claudeDesignResetDate  = isoDate(claudeDesign?["resets_at"])

        // Synthesise used/limit from percentage for backward-compat with UI (shows "42/100")
        let sessionUsed  = Int((sessionPct * 100).rounded())
        // A window is "present" when the API sends an object for it, even at 0%.
        // Keying this off pct > 0 made a fresh or barely used window show as
        // "No data" instead of 0% (pre-existing since 2.x, surfaced in #6 testing).
        let sessionLimit = fiveHour != nil ? 100 : 0
        let msgUsed      = Int((weeklyPct * 100).rounded())
        let msgLimit     = sevenDay != nil ? 100 : 0

        // Weekly reset label derived from Date (replaces raw "Fri 10:00 AM" from DOM)
        var weeklyResetText = ""
        if let wd = weeklyResetDate {
            let f = DateFormatter()
            f.dateFormat = "EEE h:mm a"
            weeklyResetText = f.string(from: wd)
        }

        var data = UsageData(
            planType:        planType(from: tierRaw),
            messagesUsed:    msgUsed,
            messagesLimit:   msgLimit,
            resetDate:       resetDate,
            rateLimitStatus: "Normal",
            lastUpdated:     Date()
        )
        data.sessionUsed      = sessionUsed
        data.sessionLimit     = sessionLimit
        data.weeklyResetDate  = weeklyResetDate
        data.weeklyResetText  = weeklyResetText
        data.sonnetPercentage        = sonnetPct
        data.sonnetResetDate         = sonnetResetDate
        data.claudeDesignPercentage  = claudeDesignPct
        data.claudeDesignResetDate   = claudeDesignResetDate

        // Extra usage — only when is_enabled == true
        if extraUsage?["is_enabled"] as? Bool == true ||
           extraUsage?["is_enabled"] as? Int == 1 {
            data.extraUsageSpent = doubleValue(extraUsage?["used_credits"])
            data.extraUsageLimit = doubleValue(extraUsage?["monthly_limit"])
        }

        return data
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    private static func doubleValue(_ v: Any?) -> Double {
        if let d = v as? Double { return d }
        if let i = v as? Int    { return Double(i) }
        return 0
    }

    private static func utilization(_ window: [String: Any]?) -> Double {
        guard let v = window?["utilization"] else { return 0 }
        if let d = v as? Double { return min(1.0, d / 100.0) }
        if let i = v as? Int    { return min(1.0, Double(i) / 100.0) }
        return 0
    }

    private static func isoDate(_ v: Any?) -> Date? {
        guard let s = v as? String, !s.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: s)
    }

    private static func planType(from tier: String) -> String {
        let t = tier.lowercased()
        if t.contains("max")  { return "Max" }
        if t.contains("pro")  { return "Pro" }
        if t.contains("team") { return "Team" }
        if t.contains("free") { return "Free" }
        return tier.isEmpty ? "Unknown" : tier
    }
}
