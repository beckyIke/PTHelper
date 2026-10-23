import Foundation
import Supabase
import Security
internal import Auth

nonisolated struct ClinicalConfiguration {
    let apiURL: URL
    let identityURL: URL?
    let anonymousKey: String?
    let isDemo: Bool
    static func current() -> ClinicalConfiguration? {
        #if DEBUG
        if let text = ProcessInfo.processInfo.environment["PTHELPER_CLINICAL_DEMO_URL"],
           let url = URL(string: text), ["127.0.0.1","localhost"].contains(url.host ?? ""), url.scheme == "http" {
            return ClinicalConfiguration(apiURL: url, identityURL: nil, anonymousKey: nil, isDemo: true)
        }
        #endif
        guard let api = Bundle.main.object(forInfoDictionaryKey: "ClinicalAPIURL") as? String, let apiURL = URL(string: api), apiURL.scheme == "https",
              let identity = Bundle.main.object(forInfoDictionaryKey: "ClinicalIdentityURL") as? String, let identityURL = URL(string: identity), identityURL.scheme == "https",
              let key = Bundle.main.object(forInfoDictionaryKey: "ClinicalAnonymousKey") as? String, !key.isEmpty else { return nil }
        return ClinicalConfiguration(apiURL: apiURL, identityURL: identityURL, anonymousKey: key, isDemo: false)
    }
}

nonisolated struct ClinicalKeychain: AuthLocalStorage {
    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.spotlily.PTHelper.clinical", kSecAttrAccount as String: key]
    }
    func store(key: String, value: Data) throws {
        try remove(key: key)
        var q = query(key); q[kSecValueData as String] = value
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw ClinicalError.unauthorized }
    }
    func retrieve(key: String) throws -> Data? {
        var q = query(key); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?; let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw ClinicalError.unauthorized }; return result as? Data
    }
    func remove(key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ClinicalError.unauthorized }
    }
}
@MainActor final class ClinicalAPIClient {
    let configuration: ClinicalConfiguration
    private let identity: SupabaseClient?
    private let http: URLSession
    private var demoCookie: String?
    init(configuration: ClinicalConfiguration, http: URLSession? = nil) {
        self.configuration = configuration
        if let url = configuration.identityURL, let key = configuration.anonymousKey {
            identity = SupabaseClient(supabaseURL: url, supabaseKey: key, options: .init(auth: .init(
                storage: ClinicalKeychain(), storageKey: "pthelper.clinical.auth", emitLocalSessionAsInitialSession: false)))
        } else { identity = nil }
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = nil; settings.httpShouldSetCookies = false
        self.http = http ?? URLSession(configuration: settings)
    }
    func signIn(email: String, password: String) async throws {
        if configuration.isDemo {
            #if DEBUG
            var request = URLRequest(url: configuration.apiURL.appendingPathComponent("api/auth/demo"))
            request.httpMethod = "POST"; request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(configuration.apiURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")), forHTTPHeaderField: "Origin")
            request.httpBody = Data("{\"role\":\"patient\"}".utf8)
            let (_, response) = try await http.data(for: request)
            guard let response = response as? HTTPURLResponse, response.statusCode == 200,
                  let header = response.value(forHTTPHeaderField: "Set-Cookie") else { throw ClinicalError.unauthorized }
            demoCookie = header.components(separatedBy: ";").first
            return
            #endif
        }
        guard let identity else { throw ClinicalError.unconfigured }
        try await identity.auth.signIn(email: email, password: password)
    }
    func signOut() async {
        demoCookie = nil
        try? await identity?.auth.signOut()
    }
    func request<T: Decodable>(_ endpoint: String, method: String = "GET", body: Data? = nil) async throws -> T {
        guard !endpoint.contains(".."), !endpoint.hasPrefix("/") else { throw ClinicalError.invalidResponse }
        guard let url = URL(string: "api/" + endpoint, relativeTo: configuration.apiURL.appendingPathComponent("/")) else { throw ClinicalError.invalidResponse }
        var request = URLRequest(url: url); request.httpMethod = method; request.httpBody = body
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if configuration.isDemo {
            #if DEBUG
            guard let demoCookie else { throw ClinicalError.unauthorized }
            request.setValue(demoCookie, forHTTPHeaderField: "Cookie")
            request.setValue(configuration.apiURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")), forHTTPHeaderField: "Origin")
            #else
            throw ClinicalError.unconfigured
            #endif
        } else {
            guard let identity else { throw ClinicalError.unconfigured }
            let session = try await identity.auth.session
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        }
        let (data,response) = try await http.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw ClinicalError.invalidResponse }
        if response.statusCode == 401 || response.statusCode == 403 { throw ClinicalError.unauthorized }
        guard (200..<300).contains(response.statusCode) else { throw ClinicalError.server(response.statusCode) }
        return try ClinicalJSON.decoder().decode(T.self, from: data)
    }
}
