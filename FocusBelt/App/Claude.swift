import Foundation

/// The model, asked straight from the phone: Claude Haiku on Mikolas's own Console key, which CI
/// bakes into Info.plist (FBClaudeKey, from the ANTHROPIC_API_KEY Actions secret; never in git).
/// Replaced the free Gemini key on 2026-12-05, when that key answered 402 on every model.
///
/// Callers hand over the verdict schema in Gemini's shape (OBJECT, STRING), so it is turned into
/// the JSON Schema that structured output wants. Haiku takes no temperature; effort low keeps an
/// answer near a second. Cost: about 1/40 of a cent a check.
enum Claude {
    static let model = "claude-haiku-5-5"

    enum Failure: Error {
        case noKey
        case refusedKey(Int)
        case unavailable(String)
    }

    static var key: String {
        (Bundle.main.object(forInfoDictionaryKey: "FBClaudeKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static var hasKey: Bool { key.count > 20 }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 9
        config.timeoutIntervalForResource = 12
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    static func ask(system: String, prompt: String, schema: Any) async throws -> String {
        guard hasKey else { throw Failure.noKey }
        let body: [String: Any] = [
            "model": model,
            // Haiku thinks a little before it answers, and that counts here too.
            "max_tokens": 2000,
            "system": system,
            "messages": [["role": "user", "content": prompt]],
            "output_config": [
                "effort": "low",
                "format": ["type": "json_schema", "schema": jsonSchema(schema)],
            ],
        ]
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw Failure.unavailable(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw Failure.refusedKey(status) }
        guard status == 200 else { throw Failure.unavailable("Claude answered \(status)") }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.unavailable("Claude sent an unreadable answer")
        }
        let stop = root["stop_reason"] as? String ?? ""
        if stop == "refusal" || stop == "max_tokens" { throw Failure.unavailable("Claude stopped: \(stop)") }
        let blocks = root["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        if text.isEmpty { throw Failure.unavailable("Claude gave an empty answer") }
        return text
    }

    /// Gemini's schema (OBJECT, STRING, nullable) as JSON Schema: lower-case types, and every
    /// object closed with additionalProperties false, which structured output requires.
    static func jsonSchema(_ value: Any) -> Any {
        guard let node = value as? [String: Any] else { return value }
        var out: [String: Any] = [:]
        let type = (node["type"] as? String)?.lowercased()
        if let type = type { out["type"] = type }
        if let description = node["description"] { out["description"] = description }
        if let options = node["enum"] as? [Any] { out["enum"] = options }
        if type == "object" {
            let properties = node["properties"] as? [String: Any] ?? [:]
            out["properties"] = properties.mapValues { jsonSchema($0) }
            if let required = node["required"] as? [Any] { out["required"] = required }
            out["additionalProperties"] = false
        }
        if type == "array", let items = node["items"] { out["items"] = jsonSchema(items) }
        if (node["nullable"] as? Bool) == true { return ["anyOf": [out, ["type": "null"]]] }
        return out
    }
}
