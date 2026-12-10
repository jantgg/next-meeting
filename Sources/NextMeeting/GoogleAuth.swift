import AppKit
import CryptoKit
import Foundation

enum AuthError: LocalizedError {
    case missingCredentials
    case notSignedIn
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials: return "Falta credentials.json"
        case .notSignedIn: return "Sin sesión iniciada"
        case .failed(let msg): return msg
        }
    }
}

/// OAuth 2.0 de Google para apps de escritorio (loopback + PKCE).
final class GoogleAuth {
    static let scope = "https://www.googleapis.com/auth/calendar.readonly"
    private static let refreshKey = "refresh_token"

    static var configDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NextMeeting", isDirectory: true)
    }

    static var credentialsURL: URL {
        configDirectory.appendingPathComponent("credentials.json")
    }

    private struct Credentials: Decodable {
        let client_id: String
        let client_secret: String?
    }

    private struct CredentialsFile: Decodable {
        let installed: Credentials?
        let web: Credentials?
    }

    private struct TokenResponse: Decodable {
        let access_token: String?
        let expires_in: Double?
        let refresh_token: String?
        let error: String?
        let error_description: String?
    }

    private var accessToken: String?
    private var expiry = Date.distantPast
    private var pendingServer: LoopbackServer?

    var hasCredentials: Bool {
        FileManager.default.fileExists(atPath: Self.credentialsURL.path)
    }

    var isSignedIn: Bool { Keychain.get(Self.refreshKey) != nil }

    private func loadCredentials() throws -> Credentials {
        guard let data = try? Data(contentsOf: Self.credentialsURL) else {
            throw AuthError.missingCredentials
        }
        guard let file = try? JSONDecoder().decode(CredentialsFile.self, from: data),
              let creds = file.installed ?? file.web else {
            throw AuthError.failed("credentials.json no tiene el formato esperado")
        }
        return creds
    }

    func signIn() async throws {
        let creds = try loadCredentials()

        pendingServer?.cancel()
        let server = try LoopbackServer()
        pendingServer = server
        defer { if pendingServer === server { pendingServer = nil } }

        let port = try await server.start()
        let redirectURI = "http://127.0.0.1:\(port)"
        let verifier = Self.randomURLSafe(bytes: 48)
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomURLSafe(bytes: 16)

        var comps = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        comps.queryItems = [
            .init(name: "client_id", value: creds.client_id),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Self.scope),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state),
            .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent"),
        ]
        NSWorkspace.shared.open(comps.url!)

        let params = try await server.waitForRedirect()
        if let error = params["error"] { throw AuthError.failed("Google: \(error)") }
        guard params["state"] == state, let code = params["code"] else {
            throw AuthError.failed("Respuesta de Google no válida")
        }

        var form = [
            "code": code,
            "client_id": creds.client_id,
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": verifier,
        ]
        if let secret = creds.client_secret { form["client_secret"] = secret }

        let token = try await postToken(form)
        guard let refresh = token.refresh_token else {
            throw AuthError.failed("Google no devolvió refresh token")
        }
        Keychain.set(refresh, for: Self.refreshKey)
        store(token)
    }

    func signOut() {
        Keychain.delete(Self.refreshKey)
        accessToken = nil
        expiry = .distantPast
    }

    func invalidateAccessToken() {
        accessToken = nil
        expiry = .distantPast
    }

    func validAccessToken() async throws -> String {
        if let accessToken, expiry > Date().addingTimeInterval(60) { return accessToken }
        guard let refresh = Keychain.get(Self.refreshKey) else { throw AuthError.notSignedIn }
        let creds = try loadCredentials()

        var form = [
            "refresh_token": refresh,
            "client_id": creds.client_id,
            "grant_type": "refresh_token",
        ]
        if let secret = creds.client_secret { form["client_secret"] = secret }

        do {
            let token = try await postToken(form)
            store(token)
            guard let accessToken else { throw AuthError.failed("Sin access token") }
            return accessToken
        } catch AuthError.failed(let msg) where msg.contains("invalid_grant") {
            signOut() // el refresh token ha caducado o se ha revocado
            throw AuthError.notSignedIn
        }
    }

    private func store(_ token: TokenResponse) {
        accessToken = token.access_token
        expiry = Date().addingTimeInterval(token.expires_in ?? 3000)
    }

    private func postToken(_ form: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.formEncode(form).utf8)

        let (data, _) = try await URLSession.shared.data(for: request)
        let token = try JSONDecoder().decode(TokenResponse.self, from: data)
        if let error = token.error {
            throw AuthError.failed("\(error): \(token.error_description ?? "")")
        }
        return token
    }

    // MARK: - Utilidades

    private static func formEncode(_ form: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.map { key, value in
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(key)=\(v)"
        }.joined(separator: "&")
    }

    private static func randomURLSafe(bytes: Int) -> String {
        var buffer = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes, &buffer)
        return base64URL(Data(buffer))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
