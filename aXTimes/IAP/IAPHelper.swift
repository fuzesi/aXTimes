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

public typealias ProductIdentifier = String
public typealias ProductsRequestCompletionHandler = (_ success: Bool, _ products: [SKProduct]?) -> ()

@MainActor
final class IAPHelper: NSObject {
    nonisolated static let IAPHelperPurchaseNotification = "IAPHelperPurchaseNotification"
    fileprivate let productIdentifiers: Set<ProductIdentifier>
    private let defaults: UserDefaults
    private let notificationCenter: NotificationCenter
    private let startRestore: () -> Void
    fileprivate var purchasedProductIdentifiers = Set<ProductIdentifier>()
    fileprivate var productsRequest: SKProductsRequest?
    fileprivate var productsRequestCompletionHandler: ProductsRequestCompletionHandler?
    private var restoreCompletion: ((Result<Int, Error>) -> Void)?
    private var restoredProductIDs = Set<ProductIdentifier>()

    public init(productIds: Set<ProductIdentifier>, defaults: UserDefaults = .standard,
                notificationCenter: NotificationCenter = .default, observePaymentQueue: Bool = true,
                startRestore: @escaping () -> Void = { SKPaymentQueue.default().restoreCompletedTransactions() }) {
        productIdentifiers = productIds
        self.defaults = defaults
        self.notificationCenter = notificationCenter
        self.startRestore = startRestore
        for productIdentifier in productIds {
            let purchased = defaults.bool(forKey: productIdentifier)
            if purchased {
                purchasedProductIdentifiers.insert(productIdentifier)
                print("Previously purchased: \(productIdentifier)")
            } else {
                print("Not purchased: \(productIdentifier)")
            }
        }
        super.init()
        if observePaymentQueue {
            SKPaymentQueue.default().add(self)
        }
    }
}

// MARK: - StoreKit API

extension IAPHelper {

    /// saves the user’s completion handler for future execution. It then creates and initiates a request to Apple via an SKProductsRequest object
    public func requestProducts(completionHandler: @escaping ProductsRequestCompletionHandler) {
        productsRequest?.cancel()
        productsRequestCompletionHandler = completionHandler

        productsRequest = SKProductsRequest(productIdentifiers: productIdentifiers)
        productsRequest!.delegate = self
        productsRequest!.start()
    }

    public func buyProduct(_ product: SKProduct) {
        print("Buying \(product.productIdentifier)...")
        let payment = SKPayment(product: product)
        SKPaymentQueue.default().add(payment)
    }

    @objc public func isProductPurchased(_ productIdentifier: ProductIdentifier) -> Bool {
        return purchasedProductIdentifiers.contains(productIdentifier)
    }

    public class func canMakePayments() -> Bool {
        return SKPaymentQueue.canMakePayments()
    }

    public func restorePurchases(completion: @escaping (Result<Int, Error>) -> Void) {
        guard restoreCompletion == nil else { return }
        restoredProductIDs.removeAll()
        restoreCompletion = completion
        startRestore()
    }
}

// MARK: - SKProductsRequestDelegate

extension IAPHelper: SKProductsRequestDelegate {

    nonisolated func productsRequest(_ request: SKProductsRequest, didReceive response: SKProductsResponse) {
        let products = response.products
        let requestID = ObjectIdentifier(request)
        DispatchQueue.main.async {
            self.finishRequest(requestID, products: products)
        }
    }

    nonisolated func request(_ request: SKRequest, didFailWithError error: Error) {
        let requestID = ObjectIdentifier(request)
        DispatchQueue.main.async {
            self.finishRequest(requestID, products: nil)
        }
    }

    private func finishRequest(_ requestID: ObjectIdentifier, products: [SKProduct]?) {
        // A cancelled request can still reply after its replacement has started.
        guard let current = productsRequest, ObjectIdentifier(current) == requestID else { return }
        let completion = productsRequestCompletionHandler
        productsRequest = nil
        productsRequestCompletionHandler = nil
        completion?(products != nil, products)
    }
}

// MARK: - SKPaymentTransactionObserver

extension IAPHelper: SKPaymentTransactionObserver {

    nonisolated func paymentQueue(_ queue: SKPaymentQueue, updatedTransactions transactions: [SKPaymentTransaction]) {
        // Enqueue updates and restore completion on the same queue in delivery order.
        DispatchQueue.main.async {
            self.processTransactions(transactions)
        }
    }

    private func processTransactions(_ transactions: [SKPaymentTransaction]) {
        for transaction in transactions {
            switch (transaction.transactionState) {
            case .purchased:
                complete(transaction: transaction)
                break
            case .failed:
                fail(transaction: transaction)
                break
            case .restored:
                restore(transaction: transaction)
                break
            case .deferred:
                break
            case .purchasing:
                break
            @unknown default:
                continue
            }
        }
    }

    private func complete(transaction: SKPaymentTransaction) {
        print("complete...")
        deliverPurchaseNotificationFor(identifier: transaction.payment.productIdentifier)
        SKPaymentQueue.default().finishTransaction(transaction)
    }

    private func restore(transaction: SKPaymentTransaction) {
        guard let productIdentifier = transaction.original?.payment.productIdentifier else { return }

        print("restore... \(productIdentifier)")
        if restoreCompletion != nil && productIdentifiers.contains(productIdentifier) {
            restoredProductIDs.insert(productIdentifier)
        }
        deliverPurchaseNotificationFor(identifier: productIdentifier)
        SKPaymentQueue.default().finishTransaction(transaction)
    }

    nonisolated func paymentQueueRestoreCompletedTransactionsFinished(_ queue: SKPaymentQueue) {
        DispatchQueue.main.async {
            let completion = self.restoreCompletion
            self.restoreCompletion = nil
            completion?(.success(self.restoredProductIDs.count))
        }
    }

    nonisolated func paymentQueue(_ queue: SKPaymentQueue, restoreCompletedTransactionsFailedWithError error: Error) {
        DispatchQueue.main.async {
            let completion = self.restoreCompletion
            self.restoreCompletion = nil
            completion?(.failure(error))
        }
    }

    private func fail(transaction: SKPaymentTransaction) {
        print("fail...")
        if let transactionError = transaction.error as NSError? {
            if transactionError.code != SKError.paymentCancelled.rawValue {
                print("Transaction Error: \(String(describing: transaction.error?.localizedDescription))")
            }
        }

        SKPaymentQueue.default().finishTransaction(transaction)
    }

    func deliverPurchaseNotificationFor(identifier: String?) {
        guard let identifier = identifier else { return }

        purchasedProductIdentifiers.insert(identifier)
        defaults.set(true, forKey: identifier)
        defaults.synchronize()
        notificationCenter.post(name: NSNotification.Name(rawValue: IAPHelper.IAPHelperPurchaseNotification), object: identifier)
    }
}

