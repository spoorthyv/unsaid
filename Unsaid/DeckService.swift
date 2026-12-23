import Foundation

struct DeckError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Asks the Unsaid server (server/ in this repo) for a deck. The server checks the purchase with Apple,
/// then streams Claude's answer through, so the loading screen can count words as they arrive.
enum DeckService {
    /// Where the server runs. The simulator uses the local test server (`npm run local` in server/);
    /// everything else uses the deployed Worker.
    static var serverURL: URL {
        #if DEBUG && targetEnvironment(simulator)
        URL(string: "http://localhost:8787")!
        #else
        URL(string: "https://unsaid-api.unsaid-api.workers.dev")!
        #endif
    }

    static let cardCount = 100
    static let tabooCount = 5
    static let maxPrompt = 500

    struct Deck { let title: String; let cards: [Card] }

    static func generate(prompt: String, transactionJWS: String,
                         onProgress: @escaping (Int) -> Void) async throws -> Deck {
        var req = URLRequest(url: serverURL.appending(path: "v1/deck"))
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["prompt": prompt, "transaction": transactionJWS])

        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var data = Data()
            for try await b in bytes { data.append(b) }
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let msg = (obj?["error"] as? [String: Any])?["message"] as? String
            throw DeckError(message: msg ?? "Something went wrong (\(status)). Try again — you won't be charged again.")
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
                throw DeckError(message: "The word generator is busy right now. Try again in a minute — you won't be charged again.")
            default:
                break
            }
        }

        if stopReason == "refusal" {
            throw DeckError(message: "That prompt can't be turned into cards. Try a different one — you won't be charged again.")
        }
        guard let parsed = try? JSONDecoder().decode(Output.self, from: Data(text.utf8)) else {
            throw DeckError(message: "Your words didn't come through. Try again — you won't be charged again.")
        }
        let cards = clean(parsed.cards)
        if cards.count < 10 {
            throw DeckError(message: "Only \(cards.count) words came back. Try a broader prompt — you won't be charged again.")
        }
        let title = parsed.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Deck(title: title.isEmpty || isBlocked(title) ? String(prompt.prefix(30)) : title, cards: cards)
    }

    /// The cards already made for a past purchase, or nil if the server has none for it. Never makes new ones.
    static func restore(transactionJWS: String) async throws -> Deck? {
        var req = URLRequest(url: serverURL.appending(path: "v1/restore"))
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["transaction": transactionJWS])
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200, let parsed = try? JSONDecoder().decode(Output.self, from: data) else {
            throw DeckError(message: "Couldn't restore your categories right now. Try again in a minute.")
        }
        let cards = clean(parsed.cards)
        return cards.isEmpty ? nil : Deck(title: parsed.title ?? "My Category", cards: cards)
    }

    private struct Output: Decodable { let title: String?; let cards: [Card] }

    /// Drops repeats and blanks, and tidies the capitals.
    /// A backstop for the PG-13 rule on the server. Whole words only. Keep in step with server/src/index.js.
    private static let blocked = #"\b(penis(es)?|vaginas?|dildos?|vibrators?|orgasms?|porn|porno|pornography|blowjobs?|handjobs?|boobs?|tits|clitoris|masturbat\w*|fuck\w*|motherfuck\w*|(bull)?shit(s|ty)?|cunts?|sluts?|whores?|gyps(y|ies)|retard(s|ed)?)\b"#
    private static func isBlocked(_ s: String) -> Bool {
        s.range(of: blocked, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func clean(_ raw: [Card]) -> [Card] {
        var seen = Set<String>()
        var cards: [Card] = []
        for c in raw {
            let word = c.word.trimmingCharacters(in: .whitespacesAndNewlines)
            let taboo = c.taboo.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && !isBlocked($0) && $0.lowercased() != word.lowercased() }
                .prefix(tabooCount)
            let k = word.lowercased()
            if word.isEmpty || isBlocked(word) || taboo.isEmpty || seen.contains(k) { continue }
            seen.insert(k)
            cards.append(Card(word: word.capitalizingFirst, taboo: taboo.map(\.capitalizingFirst)))
        }
        return cards
    }
}
