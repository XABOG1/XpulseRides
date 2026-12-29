import AuthenticationServices
import Foundation

enum AuthError: LocalizedError {
    case cloudNotConfigured
    case invalidResponse
    case serverError(String)
    case missingIdentityToken

    var errorDescription: String? {
        switch self {
        case .cloudNotConfigured:
            return "Configura tus credenciales de Supabase en AppConfig.swift para habilitar cuentas en la nube."
        case .invalidResponse:
            return "Respuesta inesperada del servidor de autenticación."
        case .serverError(let message):
            return message
        case .missingIdentityToken:
            return "No se recibió el token de identidad de Apple."
        }
    }
}

/// Handles authentication via Email/Password and Sign in with Apple against a Supabase backend.
/// Google Sign-In can be added later with the official GoogleSignIn-iOS SDK while keeping Sign in with Apple.
final class AuthService {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func signIn(email: String, password: String) async throws -> AuthSession {
        try ensureConfigured()
        let url = try authURL(path: "/auth/v1/token?grant_type=password")
        let body: [String: Any] = ["email": email, "password": password]
        return try await performAuthRequest(url: url, body: body, provider: .email)
    }

    func signUp(email: String, password: String, displayName: String) async throws -> AuthSession {
        try ensureConfigured()
        let url = try authURL(path: "/auth/v1/signup")
        let body: [String: Any] = [
            "email": email,
            "password": password,
            "data": ["display_name": displayName]
        ]
        return try await performAuthRequest(url: url, body: body, provider: .email)
    }

    func signInWithApple(credential: ASAuthorizationAppleIDCredential) async throws -> AuthSession {
        guard let tokenData = credential.identityToken,
              let idToken = String(data: tokenData, encoding: .utf8) else {
            throw AuthError.missingIdentityToken
        }

        // Allow local Apple profile usage even before Supabase is configured
        if !AppConfig.isCloudConfigured {
            let fullName = [credential.fullName?.givenName, credential.fullName?.familyName]
                .compactMap { $0 }
                .joined(separator: " ")
            let user = UserProfile(
                id: credential.user,
                email: credential.email ?? "apple-user@privaterelay.appleid.com",
                displayName: fullName.isEmpty ? "Motero" : fullName,
                provider: .apple
            )
            return AuthSession(accessToken: "local-apple-session", refreshToken: nil, expiresAt: nil, user: user)
        }

        let url = try authURL(path: "/auth/v1/token?grant_type=id_token")
        let body: [String: Any] = ["provider": "apple", "id_token": idToken]
        return try await performAuthRequest(url: url, body: body, provider: .apple)
    }

    func signOut(accessToken: String?) async {
        guard AppConfig.isCloudConfigured,
              let accessToken,
              let url = try? authURL(path: "/auth/v1/logout") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        _ = try? await session.data(for: request)
    }

    private func ensureConfigured() throws {
        guard AppConfig.isCloudConfigured else {
            throw AuthError.cloudNotConfigured
        }
    }

    private func authURL(path: String) throws -> URL {
        let base = AppConfig.supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: base + path) else {
            throw AuthError.invalidResponse
        }
        return url
    }

    private func performAuthRequest(url: URL, body: [String: Any], provider: AuthProvider) async throws -> AuthSession {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if !(200...299).contains(http.statusCode) {
            let msg = (json?["error_description"] as? String)
                ?? (json?["msg"] as? String)
                ?? (json?["message"] as? String)
                ?? "Error HTTP \(http.statusCode)"
            throw AuthError.serverError(msg)
        }

        guard let accessToken = json?["access_token"] as? String,
              let userDict = json?["user"] as? [String: Any],
              let userId = userDict["id"] as? String else {
            throw AuthError.invalidResponse
        }

        let email = (userDict["email"] as? String) ?? ""
        let meta = userDict["user_metadata"] as? [String: Any]
        let displayName = (meta?["display_name"] as? String) ?? (meta?["full_name"] as? String) ?? email.components(separatedBy: "@").first ?? "Motero"
        let expiresIn = json?["expires_in"] as? TimeInterval
        let expiresAt = expiresIn.map { Date().addingTimeInterval($0) }

        return AuthSession(
            accessToken: accessToken,
            refreshToken: json?["refresh_token"] as? String,
            expiresAt: expiresAt,
            user: UserProfile(id: userId, email: email, displayName: displayName, provider: provider)
        )
    }
}
