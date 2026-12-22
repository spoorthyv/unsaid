import StoreKit

/// The one thing for sale: a custom category, as a consumable in-app purchase.
///
/// A purchase stays "unfinished" until its deck has been saved on this phone, so a failed or
/// cancelled generation never costs the player twice: the next attempt reuses the same purchase,
/// and the server sends back the deck it already made for it.
@Observable
final class Purchases {
    static let productID = "com.spoorthyv.unsaid.category"

    var product: Product?
    /// A purchase that's paid for but hasn't produced a deck yet.
    var unused: Transaction?
    private var updates: Task<Void, Never>?

    init() {
        // Purchases approved later (Ask to Buy) or made on another device arrive here.
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil {
                    await MainActor.run { self?.unused = t }
                }
            }
        }
        Task { await refresh() }
    }

    var priceText: String { product?.displayPrice ?? "$0.99" }

    func refresh() async {
        if product == nil {
            product = try? await Product.products(for: [Self.productID]).first
        }
        var found: Transaction?
        for await result in Transaction.unfinished {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil {
                found = t
                break
            }
        }
        unused = found
    }

    /// The signed purchase to send to the server: an unused one if there is one, otherwise a new purchase.
    /// Returns nil if the player cancels Apple's payment sheet.
    func purchaseForDeck() async throws -> (transaction: Transaction, jws: String)? {
        await refresh()
        for await result in Transaction.unfinished {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil {
                return (t, result.jwsRepresentation)
            }
        }
        guard let product else {
            throw DeckError(message: "Couldn't reach the App Store. Check your connection and try again.")
        }
        switch try await product.purchase() {
        case .success(let result):
            guard case .verified(let t) = result else {
                throw DeckError(message: "Apple couldn't confirm that purchase. You haven't been charged twice — try again.")
            }
            unused = t
            return (t, result.jwsRepresentation)
        case .userCancelled:
            return nil
        case .pending:
            throw DeckError(message: "Your purchase is waiting for approval. Once it's approved, tap Make 100 Cards again.")
        @unknown default:
            return nil
        }
    }

    /// Whether this iPhone can look up categories that were already delivered. Apple added that in iOS 18.
    static var canRestore: Bool {
        if #available(iOS 18.0, *) { true } else { false }
    }

    /// Every category this Apple account has bought and not had refunded.
    func history() async -> [(transaction: Transaction, jws: String)] {
        var found: [(transaction: Transaction, jws: String)] = []
        for await result in Transaction.all {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil {
                found.append((t, result.jwsRepresentation))
            }
        }
        return found.sorted { $0.transaction.purchaseDate < $1.transaction.purchaseDate }
    }

    /// Purchases that are paid for but haven't produced a deck yet.
    func unfinishedIDs() async -> Set<UInt64> {
        var ids = Set<UInt64>()
        for await result in Transaction.unfinished { ids.insert(result.unsafePayloadValue.id) }
        return ids
    }

    /// Uses up the purchase once its deck is safely saved.
    func finish(_ t: Transaction) async {
        await t.finish()
        if unused?.id == t.id { unused = nil }
    }
}
