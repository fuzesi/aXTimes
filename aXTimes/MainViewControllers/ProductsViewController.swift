//
//  ProductsViewController.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 26.02.18.
//  Copyright © 2018 aXimilate. All rights reserved.
//

import UIKit
import StoreKit

class ProductsViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private var product: Product?
    private var loadTask: Task<Void, Never>?
    private var busy = false
    private var unlocked: Bool { IAPProducts.store.isProductPurchased(IAPProducts.projects) }

    private let cellIdentifier = String(describing: ProductCell.self)

    lazy var tableView: UITableView = {
        let tableView = UITableView(frame: .zero, style: .insetGrouped)
        let nib = UINib(nibName: cellIdentifier, bundle: nil)
        tableView.register(nib, forCellReuseIdentifier: cellIdentifier)
        tableView.delegate = self
        tableView.dataSource = self
        return tableView
    }()

    lazy var activityIndicator: UIActivityIndicatorView = {
        let activityIndicator = UIActivityIndicatorView()
        activityIndicator.style = .medium
        activityIndicator.hidesWhenStopped = true
        return activityIndicator
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)

        title = LocalizationConstants.premiumFeatures
        let heading = UILabel()
        heading.text = title
        heading.font = ReportStyle.light(15)
        heading.textAlignment = .center
        heading.numberOfLines = 2
        heading.textColor = DetailPalette.ink
        heading.lineBreakMode = .byWordWrapping
        heading.accessibilityTraits.insert(.header)
        heading.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        navigationItem.titleView = heading

        view.addSubview(tableView)
        view.addSubview(activityIndicator)
        for subview in [tableView, activityIndicator] as [UIView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                subview.topAnchor.constraint(equalTo: view.topAnchor),
                subview.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                subview.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                subview.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
        }

        let refreshControl = UIRefreshControl()
        refreshControl.addTarget(self, action: #selector(ProductsViewController.reload), for: .valueChanged)
        tableView.refreshControl = refreshControl

        let restoreButton = UIBarButtonItem(title: LocalizationConstants.restore,
            style: .plain,
            target: self,
            action: #selector(ProductsViewController.restoreTapped(_:))
        )
        restoreButton.setTitleTextAttributes([.foregroundColor: DetailPalette.teal], for: .normal)
        navigationItem.rightBarButtonItem = restoreButton

        NotificationCenter.default.addObserver(self, selector: #selector(ProductsViewController.handlePurchaseNotification(_:)),
            name: NSNotification.Name(rawValue: IAPHelper.IAPHelperPurchaseNotification),
            object: nil)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }

    @objc func reload() {
        loadTask?.cancel()
        activityIndicator.startAnimating()
        loadTask = Task { [weak self] in
            let products = try? await IAPProducts.store.requestProducts()
            guard let self, !Task.isCancelled else { return }
            product = products?.first { $0.id == IAPProducts.projects }
            loadTask = nil
            activityIndicator.stopAnimating()
            tableView.refreshControl?.endRefreshing()
            tableView.reloadData()
        }
    }

    private func setBusy(_ value: Bool) {
        busy = value
        navigationItem.rightBarButtonItem?.isEnabled = !value
        tableView.reloadData()
    }

    private func showResult(title: String, message: String) {
        guard viewIfLoaded?.window != nil else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: "Dismiss"), style: .default))
        present(alert, animated: true)
    }

    @objc func restoreTapped(_ sender: AnyObject) {
        guard !busy else { return }
        setBusy(true)
        Task { [weak self] in
            defer { self?.setBusy(false) }
            let message: String
            do {
                let count = try await IAPProducts.store.restorePurchases()
                if count > 0 {
                    message = NSLocalizedString("restore_result_success", comment: "Restored by Apple")
                } else if self?.unlocked == true {
                    message = NSLocalizedString("restore_result_local", comment: "Local unlock retained")
                } else {
                    message = NSLocalizedString("restore_result_empty", comment: "No entitlement")
                }
            } catch StoreKitError.userCancelled {
                message = NSLocalizedString("restore_cancelled", comment: "Restore cancelled")
            } catch {
                message = String(format: NSLocalizedString("restore_result_error", comment: "Restore failed"), error.localizedDescription)
            }
            self?.showResult(title: LocalizationConstants.restore, message: message)
        }
    }

    private func buy(_ product: Product) {
        guard !busy, !unlocked, let scene = view.window?.windowScene else { return }
        setBusy(true)
        Task { [weak self] in
            defer { self?.setBusy(false) }
            do {
                let result = try await IAPProducts.store.buyProduct(product, in: scene)
                if case .pending = result {
                    self?.showResult(title: product.displayName, message: NSLocalizedString("purchase_pending", comment: "Pending approval"))
                }
            } catch StoreKitError.userCancelled {
                return
            } catch {
                self?.showResult(title: product.displayName, message: error.localizedDescription)
            }
        }
    }

    @objc func handlePurchaseNotification(_ notification: Notification) {
        guard notification.object as? String == IAPProducts.projects else { return }
        tableView.reloadData()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        // Keep the existing checkmark visible even if the catalog is unavailable.
        unlocked || product != nil || loadTask == nil ? 1 : 0
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: cellIdentifier, for: indexPath) as! ProductCell
        cell.configure(product: product, unlocked: unlocked, busy: busy)
        SettingsStyle.standard(cell)
        cell.selectionStyle = .none
        cell.buyButtonHandler = { [weak self] product in self?.buy(product) }
        return cell
    }
}
