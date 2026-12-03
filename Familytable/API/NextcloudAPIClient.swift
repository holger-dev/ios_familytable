import Foundation

/// Spricht mit der Nextcloud-App „familytable“ über /index.php/apps/familytable/api/v1.
/// Anmeldung per Basic Auth mit App-Passwort, `OCS-APIREQUEST: true` umgeht die CSRF-Prüfung.
final class NextcloudAPIClient: FamilytableAPI, @unchecked Sendable {
    let credentials: Credentials
    var hasCookbook: Bool { true }
    private let session: URLSession
    private let base: URL

    init(credentials: Credentials, session: URLSession = .shared) {
        self.credentials = credentials
        self.session = session
        self.base = credentials.server.appendingPathComponent("index.php/apps/familytable/api/v1")
    }

    // MARK: Familie

    func families() async throws -> [FamilySummary] {
        let list: [NC.Family] = try await get("families")
        return list.map(\.summary)
    }

    func family(_ familyId: Int) async throws -> FamilyDetail {
        let f: NC.Family = try await get("families/\(familyId)")
        return f.detail
    }

    func updateDisplay(familyId: Int, pin: String?, readonly: Bool?) async throws -> DisplayLink {
        struct Body: Encodable {
            let pin: String?
            let readonly: Bool?
            enum CodingKeys: String, CodingKey { case pin, readonly }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                if let pin { try c.encode(pin.isEmpty ? nil : pin, forKey: .pin) }   // "" → null entfernt die PIN
                try c.encodeIfPresent(readonly, forKey: .readonly)
            }
        }
        return try await send("PUT", "families/\(familyId)/display", body: Body(pin: pin, readonly: readonly))
    }

    func setNickname(familyId: Int, uid: String, nickname: String?) async throws {
        struct Body: Encodable {
            let nickname: String?
            func encode(to encoder: Encoder) throws {
                var k = encoder.container(keyedBy: Key.self)
                try k.encode(nickname, forKey: .nickname)   // null entfernt den Spitznamen
            }
            enum Key: String, CodingKey { case nickname }
        }
        let trimmed = nickname?.trimmingCharacters(in: .whitespaces)
        try await sendEmpty("PUT", "families/\(familyId)/members/\(uid)",
                            body: Body(nickname: (trimmed?.isEmpty ?? true) ? nil : String(trimmed!.prefix(32))))
    }

    func createFamily(name: String) async throws -> FamilyDetail {
        struct Body: Encodable { let name: String }
        let f: NC.Family = try await send("POST", "families", body: Body(name: name))
        return f.detail
    }

    func searchUsers(familyId: Int, query: String) async throws -> [UserMatch] {
        guard query.trimmingCharacters(in: .whitespaces).count >= 2 else { return [] }
        return try await get("families/\(familyId)/users", query: ["q": query, "limit": "20"])
    }

    func addMember(familyId: Int, uid: String, isParent: Bool) async throws {
        struct Body: Encodable { let uid: String; let isParent: Bool }
        try await sendEmpty("POST", "families/\(familyId)/members", body: Body(uid: uid, isParent: isParent))
    }

    func removeMember(familyId: Int, uid: String) async throws {
        // appendingPathComponent kodiert Sonderzeichen selbst
        try await sendEmpty("DELETE", "families/\(familyId)/members/\(uid)")
    }

    func setParents(familyId: Int, uids: [String]) async throws {
        struct Body: Encodable { let parents: [String] }
        try await sendEmpty("PUT", "families/\(familyId)/parents", body: Body(parents: uids))
    }

    func importGroupMembers(familyId: Int) async throws -> Int {
        struct Body: Encodable {}
        struct Response: Decodable { let added: Int? }
        let r: Response = try await send("POST", "families/\(familyId)/members/import-group", body: Body())
        return r.added ?? 0
    }

    // MARK: Wochenplan

    func plan(familyId: Int, week: ISOWeek) async throws -> WeekPlan {
        let plan: NC.Plan = try await get("families/\(familyId)/plan", query: ["week": week.description])
        return plan.model
    }

    func addProposal(familyId: Int, _ proposal: NewProposal) async throws -> Proposal {
        struct Body: Encodable { let date: String; let meal: Int; let title: String; let recipeId: String? }
        let body = Body(date: proposal.date, meal: Int(proposal.meal) ?? 0, title: proposal.title, recipeId: proposal.recipeId)
        let response: NC.ProposalResponse = try await send("POST", "families/\(familyId)/proposals", body: body)
        return response.proposal.model
    }

    func deleteProposal(familyId: Int, proposalId: Int) async throws {
        try await sendEmpty("DELETE", "families/\(familyId)/proposals/\(proposalId)")
    }

    func vote(familyId: Int, proposalId: Int) async throws {
        try await sendEmpty("POST", "families/\(familyId)/proposals/\(proposalId)/vote")
    }

    func unvote(familyId: Int, proposalId: Int) async throws {
        try await sendEmpty("DELETE", "families/\(familyId)/proposals/\(proposalId)/vote")
    }

    func decide(familyId: Int, date: String, meal: String, proposalId: Int) async throws {
        struct Body: Encodable { let proposalId: Int }
        try await sendEmpty("POST", "families/\(familyId)/decisions", body: Body(proposalId: proposalId))
    }

    func undecide(familyId: Int, date: String, meal: String) async throws {
        try await sendEmpty("DELETE", "families/\(familyId)/decisions/\(date)/\(meal)")
    }

    func searchRecipes(familyId: Int, query: String) async throws -> [Recipe] {
        try await get("families/\(familyId)/cookbook/search", query: ["q": query])
    }

    // MARK: Einkaufsliste

    func shoppingList(familyId: Int) async throws -> ShoppingList {
        let list: NC.Shopping = try await get("families/\(familyId)/shopping")
        return list.model
    }

    func addItem(familyId: Int, _ draft: ShoppingItemDraft) async throws -> ShoppingItem {
        let item: NC.Item = try await send("POST", "families/\(familyId)/shopping/items",
                                           body: NCItemPatch(draft: draft, isCreate: true))
        return item.item
    }

    func updateItem(familyId: Int, itemId: Int, _ draft: ShoppingItemDraft) async throws -> ShoppingItem {
        let item: NC.Item = try await send("PATCH", "families/\(familyId)/shopping/items/\(itemId)",
                                           body: NCItemPatch(draft: draft))
        return item.item
    }

    func deleteItem(familyId: Int, itemId: Int) async throws {
        try await sendEmpty("DELETE", "families/\(familyId)/shopping/items/\(itemId)")
    }

    func clearDone(familyId: Int) async throws {
        try await sendEmpty("POST", "families/\(familyId)/shopping/clear-done")
    }

    func acceptSuggestion(familyId: Int, suggestionId: Int, haveQuantity: Double?) async throws -> ShoppingItem? {
        let path = "families/\(familyId)/shopping/suggestions/\(suggestionId)/accept"
        let response: NC.AcceptResponse
        if let haveQuantity, haveQuantity > 0 {
            struct Body: Encodable { let haveQuantity: Double }
            response = try await send("POST", path, body: Body(haveQuantity: haveQuantity))
        } else {
            response = try await send("POST", path, body: [String: String]())
        }
        return response.item?.item
    }

    func dismissSuggestion(familyId: Int, suggestionId: Int) async throws {
        try await sendEmpty("POST", "families/\(familyId)/shopping/suggestions/\(suggestionId)/dismiss")
    }

    func acceptAllSuggestions(familyId: Int) async throws {
        try await sendEmpty("POST", "families/\(familyId)/shopping/suggestions/accept-all")
    }

    func setShoppingDeadline(familyId: Int, deadline: Date?) async throws {
        struct Body: Encodable { let deadline: Date?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(deadline, forKey: .deadline) // null explizit senden
            }
            enum CodingKeys: String, CodingKey { case deadline }
        }
        try await sendEmpty("PUT", "families/\(familyId)/shopping/deadline", body: Body(deadline: deadline))
    }

    func decideLeaders(familyId: Int, week: ISOWeek) async throws -> Int {
        struct Response: Decodable { let decided: Int }
        let r: Response = try await send("POST", "families/\(familyId)/plan/decide-leaders", body: ["week": week.description])
        return r.decided
    }

    func syncShoppingWithPlan(familyId: Int, week: ISOWeek?) async throws -> ShoppingSyncResult {
        let body: [String: String] = week.map { ["week": $0.description] } ?? [:]
        let r: NC.SyncResponse = try await send("POST", "families/\(familyId)/shopping/sync", body: body)
        return ShoppingSyncResult(added: r.added ?? 0, removed: r.removed ?? 0, dishes: r.dishes ?? 0)
    }

    func setShoppingDay(familyId: Int, _ day: ShoppingDay?) async throws {
        struct Body: Encodable {
            let weekday: Int?
            let time: String?
            enum CodingKeys: String, CodingKey { case shoppingWeekday, shoppingTime }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(weekday, forKey: .shoppingWeekday)   // null entfernt den Einkaufstag
                try c.encode(time, forKey: .shoppingTime)
            }
        }
        try await sendEmpty("PUT", "families/\(familyId)", body: Body(weekday: day?.weekday, time: day?.time))
    }

    func setDisplayLink(familyId: Int, enabled: Bool) async throws -> DisplayLink {
        let r = try await perform(request(enabled ? "POST" : "DELETE", "families/\(familyId)/display", body: Optional<Empty>.none))
        return try decode(r)
    }

    func shoppingUsage(familyId: Int) async throws -> [ItemUsage.Entry] {
        let list: [NC.Usage] = try await get("families/\(familyId)/shopping/usage", query: ["limit": "500"])
        return list.map(\.entry)
    }

    func forgetUsage(familyId: Int, name: String) async throws {
        try await sendEmpty("POST", "families/\(familyId)/shopping/history/forget", body: ["name": name])
    }

    // MARK: - HTTP

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            if let seconds = try? c.decode(Double.self) {
                return Date(timeIntervalSince1970: seconds)
            }
            let text = try c.decode(String.self)
            if let date = ISO8601.withFraction.date(from: text) ?? ISO8601.plain.date(from: text) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Ungültiges Datum: \(text)")
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(ISO8601.plain.string(from: date))
        }
        return e
    }()

    private enum ISO8601 {
        static let plain: ISO8601DateFormatter = {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime]
            return f
        }()
        static let withFraction: ISO8601DateFormatter = {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f
        }()
    }

    private struct Empty: Encodable {}
    private struct ErrorBody: Decodable { let error: String?; let message: String? }

    private func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        let data = try await perform(request("GET", path, query: query, body: Optional<Empty>.none))
        return try decode(data)
    }

    private func send<B: Encodable, T: Decodable>(_ method: String, _ path: String, body: B) async throws -> T {
        let data = try await perform(request(method, path, body: body))
        return try decode(data)
    }

    private func sendEmpty(_ method: String, _ path: String, query: [String: String] = [:]) async throws {
        _ = try await perform(request(method, path, query: query, body: Optional<Empty>.none))
    }

    private func sendEmpty<B: Encodable>(_ method: String, _ path: String, body: B) async throws {
        _ = try await perform(request(method, path, body: body))
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            #if DEBUG
            print("Decoding \(T.self) fehlgeschlagen: \(error)\n\(String(decoding: data, as: UTF8.self).prefix(800))")
            #endif
            throw APIError.invalidResponse
        }
    }

    private func request<B: Encodable>(_ method: String, _ path: String, query: [String: String] = [:], body: B?) throws -> URLRequest {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            comps.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: comps.url!)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue(credentials.basicAuthHeader, forHTTPHeaderField: "Authorization")
        request.setValue("true", forHTTPHeaderField: "OCS-APIREQUEST")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(LoginFlow.userAgent, forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpBody = try Self.encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                 .cannotFindHost, .timedOut, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
                throw APIError.offline
            default:
                throw error
            }
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        let body = try? JSONDecoder().decode(ErrorBody.self, from: data)
        let message = body?.error ?? body?.message
        switch http.statusCode {
        case 200..<300: return data.isEmpty ? Data("{}".utf8) : data
        case 401: throw APIError.unauthorized
        case 403: throw APIError.forbidden(message)
        case 400: throw APIError.server(status: 400, message: message ?? "Ungültige Eingabe.")
        case 404:
            // HTML-404 heißt meist: App nicht installiert
            let isJSON = (http.value(forHTTPHeaderField: "Content-Type") ?? "").contains("json")
            throw isJSON ? APIError.notFound : APIError.appMissing
        default: throw APIError.server(status: http.statusCode, message: message)
        }
    }
}
