import Foundation

struct ClaudeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Asks Claude for a deck of cards. Streams the response so the loading screen can count words as they arrive.
/// Swift has no official Anthropic SDK, so this calls the Messages API over HTTPS directly,
/// with the same request the web version sends.
enum ClaudeService {
    static let model = "claude-opus-5-5"
    static let cardCount = 100
    static let tabooCount = 5

    private static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "cards": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "word": ["type": "string"],
                        "taboo": ["type": "array", "items": ["type": "string"]],
                    ],
                    "required": ["word", "taboo"],
                    "additionalProperties": false,
                ],
            ],
        ],
        "required": ["cards"],
        "additionalProperties": false,
    ]

    static func prompt(theme: String, avoid: [String]) -> String {
        let avoidText = avoid.isEmpty ? "" :
            "\n\nWe already have cards for these words, so do not use any of them again (or near-duplicates):\n"
            + avoid.suffix(600).joined(separator: "; ")
        return """
        We are playing a party word game with friends: one player gets their team to say a word without using any of the forbidden words on the card. Make \(cardCount) cards for the theme: "\(theme)".

        For each card:
        - "word": the word or short name (1–3 words) the clue-giver has to get their team to say. It must fit the theme and be something a group of friends could reasonably guess.
        - "taboo": exactly \(tabooCount) forbidden words — the most obvious words someone would use to describe it. Single words where possible. Never repeat the card's word or a part of it.

        Make all \(cardCount) words different from each other. Mix easy, medium and hard words, leaning towards fun and recognizable. If the theme is narrow, include closely related people, places, things and phrases so you still reach \(cardCount).
        """ + avoidText
    }

    static func friendlyError(_ status: Int, _ msg: String) -> String {
        if status == 401 { return "That API key was rejected. Check it under the key button and try again." }
        if status == 403 { return "This API key doesn't have access to \(model). \(msg)" }
        if status == 429 { return "Claude is rate-limited right now. Wait a moment and try again." }
        if status == 529 || status >= 500 { return "Claude is overloaded right now. Try again in a minute." }
        if msg.range(of: "credit balance", options: .caseInsensitive) != nil {
            return "Your Anthropic account is out of credits. Add some at platform.claude.com."
        }
        return "Something went wrong (\(status)). \(msg)"
    }

    static func generate(theme: String, key: String, avoid: [String],
                         onProgress: @escaping (Int) -> Void) async throws -> [Card] {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 32000,
            "stream": true,
            "fallbacks": "default",
            "output_config": [
                "effort": "low",
                "format": ["type": "json_schema", "schema": schema],
            ],
            "messages": [["role": "user", "content": prompt(theme: theme, avoid: avoid)]],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var data = Data()
            for try await b in bytes { data.append(b) }
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let msg = (obj?["error"] as? [String: Any])?["message"] as? String ?? ""
            throw ClaudeError(message: friendlyError(status, msg))
        }

        var text = ""
        var stopReason: String?
        var count = 0
        func words(_ s: String) -> Int { s.components(separatedBy: "\"word\"").count - 1 }

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let ev = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
                  let type = ev["type"] as? String else { continue }
            switch type {
            case "content_block_start":
                // The first model declined mid-answer and another model is taking over: start the JSON fresh.
                if (ev["content_block"] as? [String: Any])?["type"] as? String == "fallback" {
                    text = ""; count = 0; onProgress(0)
                }
            case "content_block_delta":
                if let d = ev["delta"] as? [String: Any], d["type"] as? String == "text_delta",
                   let t = d["text"] as? String {
                    let tail = String(text.suffix(8))
                    text += t
                    count += words(tail + t) - words(tail)
                    onProgress(count)
                }
            case "message_delta":
                if let s = (ev["delta"] as? [String: Any])?["stop_reason"] as? String { stopReason = s }
            case "error":
                let m = ((ev["error"] as? [String: Any])?["message"] as? String) ?? "stream error"
                throw ClaudeError(message: m.range(of: "overloaded", options: .caseInsensitive) != nil
                                  ? "Claude is overloaded right now. Try again in a minute." : m)
            default:
                break
            }
        }

        if stopReason == "refusal" {
            throw ClaudeError(message: "Claude declined to make cards for that theme. Try a different one.")
        }
        struct Output: Decodable { let cards: [Card] }
        guard let parsed = try? JSONDecoder().decode(Output.self, from: Data(text.utf8)) else {
            throw ClaudeError(message: stopReason == "max_tokens"
                              ? "The word list got cut off. Please try again."
                              : "Claude's answer couldn't be read. Please try again.")
        }

        var seen = Set(avoid.map { $0.lowercased() })
        var cards: [Card] = []
        for c in parsed.cards {
            let word = c.word.trimmingCharacters(in: .whitespacesAndNewlines)
            let taboo = c.taboo.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0.lowercased() != word.lowercased() }
                .prefix(tabooCount)
            let k = word.lowercased()
            if word.isEmpty || taboo.isEmpty || seen.contains(k) { continue }
            seen.insert(k)
            cards.append(Card(word: word, taboo: Array(taboo)))
        }
        if cards.count < 10 {
            throw ClaudeError(message: "Claude only came back with \(cards.count) words. Try again or broaden the theme.")
        }
        return cards
    }
}
