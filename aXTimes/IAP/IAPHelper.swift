/*
 * Copyright (c) 2016 Razeware LLC
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 * THE SOFTWARE.
 */

import StoreKit
import UIKit

@MainActor
final class IAPHelper: NSObject {
    nonisolated static let IAPHelperPurchaseNotification = "IAPHelperPurchaseNotification"

    enum PurchaseResult { case unlocked, pending, cancelled }
    enum PurchaseError: LocalizedError {
        case unavailable, unverified, busy
        var errorDescription: String? {
            switch self {
            case .unavailable: return LocalizationConstants.notAvailable
            case .unverified: return NSLocalizedString("purchase_unverified", comment: "Verification failed")
            case .busy: return NSLocalizedString("purchase_busy", comment: "Store operation in progress")
            }
        }
    }

    private let productIDs: Set<String>
    private let defaults: UserDefaults
    private let center: NotificationCenter
    private let synchronize: () async throws -> Void
    private var updates: Task<Void, Never>?
    private var busy = false

    init(productIds: Set<String>, defaults: UserDefaults = .standard,
         notificationCenter: NotificationCenter = .default, observeUpdates: Bool = true,
         synchronize: @escaping () async throws -> Void = { try await AppStore.sync() }) {
        productIDs = productIds
        self.defaults = defaults
        center = notificationCenter
        self.synchronize = synchronize
        super.init()
        guard observeUpdates else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                guard !Task.isCancelled, let self else { break }
                guard case .verified(let transaction) = result, self.apply(transaction) else { continue }
                await transaction.finish()
            }
        }
        Task { [weak self] in
            // No authentication prompt on launch. A failed check must not remove local access.
            _ = try? await self?.refreshEntitlements()
        }
    }

    deinit { updates?.cancel() }

    // Keep the original key, including for users upgrading from StoreKit 1.
    @objc func isProductPurchased(_ id: String) -> Bool {
        productIDs.contains(id) && defaults.bool(forKey: id)
    }

    func requestProducts() async throws -> [Product] {
        try await Product.products(for: productIDs).filter { $0.type == .nonConsumable }
    }

    func buyProduct(_ product: Product, in scene: UIWindowScene? = nil) async throws -> PurchaseResult {
        guard !busy else { throw PurchaseError.busy }
        guard productIDs.contains(product.id), product.type == .nonConsumable else { throw PurchaseError.unavailable }
        if isProductPurchased(product.id) { return .unlocked }
        guard AppStore.canMakePayments else { throw PurchaseError.unavailable }
        busy = true
        defer { busy = false }
        let result: Product.PurchaseResult
        if #available(iOS 17, *), let scene {
            result = try await product.purchase(confirmIn: scene)
        } else {
            result = try await product.purchase()
        }
        switch result {
        case .success(.verified(let transaction)):
            guard transaction.productID == product.id, apply(transaction) else { throw PurchaseError.unverified }
            await transaction.finish()
            guard isProductPurchased(product.id) else { throw PurchaseError.unavailable }
            return .unlocked
        case .success(.unverified): throw PurchaseError.unverified
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: throw PurchaseError.unavailable
        }
    }

    func restorePurchases() async throws -> Int {
        guard !busy else { throw PurchaseError.busy }
        busy = true
        defer { busy = false }
        try await synchronize()
        return try await refreshEntitlements()
    }

    func refreshEntitlements() async throws -> Int {
        var restored = Set<String>()
        for await result in Transaction.currentEntitlements {
            try Task.checkCancellation()
            guard case .verified(let transaction) = result else { throw PurchaseError.unverified }
            if apply(transaction), transaction.revocationDate == nil {
                restored.insert(transaction.productID)
            }
        }
        // Refunded non-consumables are absent from currentEntitlements. Absence alone
        // is not evidence of a refund, especially when starting without a network.
        for id in productIDs.subtracting(restored) where defaults.string(forKey: originalKey(id)) != nil {
            if case .verified(let latest) = await Transaction.latest(for: id), latest.revocationDate != nil {
                _ = apply(latest)
            }
        }
        return restored.count
    }

    private func originalKey(_ id: String) -> String { id + ".storeKitOriginalID" }

    // Only verified transactions reach this method. Empty results, cancellations
    // and network failures never clear a previously stored project unlock.
    private func apply(_ transaction: Transaction) -> Bool {
        let id = transaction.productID
        guard productIDs.contains(id), transaction.productType == .nonConsumable else { return false }
        let previous = isProductPurchased(id)
        let key = originalKey(id)
        let original = transaction.environment.rawValue + "." + String(transaction.originalID)
        if transaction.revocationDate != nil {
            // A refund for a different transaction must not erase a legacy unlock.
            guard defaults.string(forKey: key) == original else { return true }
            defaults.removeObject(forKey: id)
            defaults.removeObject(forKey: key)
        } else {
            // Do not attribute a pre-existing, unlinked unlock to a new sandbox purchase.
            if !previous || defaults.string(forKey: key) != nil {
                defaults.set(original, forKey: key)
            }
            defaults.set(true, forKey: id)
        }
        if previous != isProductPurchased(id) {
            center.post(name: Notification.Name(Self.IAPHelperPurchaseNotification), object: id)
        }
        return true
    }
}
