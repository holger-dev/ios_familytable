import Foundation

/// Nextcloud Login Flow v2:
/// 1. POST {server}/index.php/login/v2 → Login-URL + Poll-Token
/// 2. Login-URL im Browser öffnen, dort meldet man sich an und erlaubt den Zugriff
/// 3. Poll-Endpunkt abfragen, bis er Server, Login-Name und App-Passwort liefert
/// https://docs.nextcloud.com/server/latest/developer_manual/client_apis/LoginFlow/index.html
struct LoginFlow: Sendable {
    struct Start: Decodable, Sendable {
        struct Poll: Decodable, Sendable {
            let token: String
            let endpoint: URL
        }
        let poll: Poll
        let login: URL
    }

    private struct PollResult: Decodable {
        let server: URL
        let loginName: String
        let appPassword: String
    }

    static let userAgent = "Familientisch (iOS)"

    var session: URLSession = .shared

    /// Macht aus „cloud.example.org“ oder „https://cloud.example.org/index.php/apps/files“ eine Basis-URL.
    static func normalizeServer(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        guard var comps = URLComponents(string: text), comps.host?.isEmpty == false else { return nil }
        var path = comps.path
        if let range = path.range(of: "/index.php") { path = String(path[..<range.lowerBound]) }
        while path.hasSuffix("/") { path.removeLast() }
        comps.path = path
        comps.query = nil
        comps.fragment = nil
        return comps.url
    }

    func start(server: URL) async throws -> Start {
        var request = URLRequest(url: server.appendingPathComponent("index.php/login/v2"))
        request.httpMethod = "POST"
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw LoginError.noNextcloud
        }
        do {
            return try JSONDecoder().decode(Start.self, from: data)
        } catch {
            throw LoginError.noNextcloud
        }
    }

    /// Fragt alle 2 Sekunden nach, bis die Anmeldung im Browser bestätigt wurde (max. 20 Minuten).
    func poll(_ start: Start) async throws -> Credentials {
        let deadline = Date().addingTimeInterval(20 * 60)
        while Date() < deadline {
            try Task.checkCancellation()
            var request = URLRequest(url: start.poll.endpoint)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            let token = start.poll.token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? start.poll.token
            request.httpBody = Data("token=\(token)".utf8)
            if let (data, response) = try? await session.data(for: request),
               let http = response as? HTTPURLResponse, http.statusCode == 200,
               let result = try? JSONDecoder().decode(PollResult.self, from: data) {
                let server = LoginFlow.normalizeServer(result.server.absoluteString) ?? result.server
                return Credentials(server: server, loginName: result.loginName, appPassword: result.appPassword)
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        throw LoginError.timeout
    }

    /// Widerruft das App-Passwort beim Abmelden.
    func revoke(_ credentials: Credentials) async {
        var request = URLRequest(url: credentials.server.appendingPathComponent("ocs/v2.php/core/apppassword"))
        request.httpMethod = "DELETE"
        request.setValue(credentials.basicAuthHeader, forHTTPHeaderField: "Authorization")
        request.setValue("true", forHTTPHeaderField: "OCS-APIREQUEST")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        _ = try? await session.data(for: request)
    }
}

enum LoginError: LocalizedError {
    case invalidServer
    case noNextcloud
    case timeout

    var errorDescription: String? {
        switch self {
        case .invalidServer: return "Bitte gib die Adresse deiner Nextcloud ein."
        case .noNextcloud: return "Unter dieser Adresse wurde keine Nextcloud gefunden."
        case .timeout: return "Die Anmeldung hat zu lange gedauert. Bitte versuche es noch einmal."
        }
    }
}
