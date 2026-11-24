import Foundation

enum ServerClient {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func signup(_ profile: Profile, password: String) async throws -> String {
        let body: [String: String] = [
            "email": profile.email, "password": password,
            "first": profile.first, "last": profile.last, "street": profile.street,
            "city": profile.city, "state": profile.state, "zip": profile.zip, "phone": profile.phone,
        ]
        let json = try await post("/api/signup", profile: profile, body: body, auth: false)
        guard let token = json["token"] as? String, !token.isEmpty else {
            throw Failure(message: (json["error"] as? String) ?? "Account was not created")
        }
        return token
    }

    static func login(_ profile: Profile, password: String) async throws -> String {
        let json = try await post("/api/login", profile: profile,
                                  body: ["email": profile.email, "password": password], auth: false)
        guard let token = json["token"] as? String, !token.isEmpty else {
            throw Failure(message: (json["error"] as? String) ?? "Sign-in failed")
        }
        return token
    }

    static func push(_ report: JunkReport, profile: Profile) async throws -> Int {
        let json = try await post("/api/reports", profile: profile, body: [
            "kind": report.kind,
            "address": report.address,
            "body": report.body,
            "note": report.note,
        ], auth: true)
        if let id = json["id"] as? Int { return id }
        if let id = json["id"] as? String, let n = Int(id) { return n }
        throw Failure(message: (json["error"] as? String) ?? "The server did not save this report")
    }

    static func file(remoteID: Int, profile: Profile) async throws {
        let json = try await post("/api/file", profile: profile, body: ["id": String(remoteID)], auth: true)
        if json["error"] != nil {
            throw Failure(message: (json["error"] as? String) ?? "Filing did not start")
        }
    }

    private static func post(_ path: String, profile: Profile, body: [String: String], auth: Bool) async throws -> [String: Any] {
        guard let base = URL(string: profile.serverURL.trimmingCharacters(in: .whitespaces)),
              let url = URL(string: path, relativeTo: base) else {
            throw Failure(message: "Server address is not a URL")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if auth {
            guard !profile.token.isEmpty else { throw Failure(message: "Sign in from Settings first") }
            req.setValue("Bearer \(profile.token)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if code >= 400 {
            throw Failure(message: (json["error"] as? String) ?? "Server returned \(code)")
        }
        return json
    }
}
