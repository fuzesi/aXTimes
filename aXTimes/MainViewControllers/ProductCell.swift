//
//  ProductCell.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 16.04.18.
//  Copyright © 2018 aXimilate. All rights reserved.
//

import UIKit
import StoreKit

final class ProductCell: UITableViewCell {
    
    var buyButtonHandler: ((Product) -> Void)?
    private var product: Product?

    func configure(product: Product?, unlocked: Bool, busy: Bool) {
        self.product = product
        textLabel?.text = product?.displayName ?? LocalizationConstants.projects
        accessoryView = nil
        accessoryType = unlocked ? .checkmark : .none
        detailTextLabel?.text = nil
        if !unlocked {
            if let product, AppStore.canMakePayments {
                detailTextLabel?.text = product.displayPrice
                let button = newBuyButton()
                button.isEnabled = !busy
                accessoryView = button
            } else {
                detailTextLabel?.text = LocalizationConstants.notAvailable
            }
        }
    }

    override func awakeFromNib() {
        super.awakeFromNib()
        // UITableView loads and configures these nib-backed cells on the main thread.
        MainActor.assumeIsolated {
            textLabel?.adjustsFontForContentSizeCategory = true
            detailTextLabel?.adjustsFontForContentSizeCategory = true
            setupTextUI()
        
            NotificationCenter.default.addObserver(self,
                                                   selector:#selector(preferredContentSizeChanged(notification:)),
                                                   name: UIContentSizeCategory.didChangeNotification,
                                                   object: nil)
        }
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    @objc private func preferredContentSizeChanged(notification: NSNotification) {
        setupTextUI()
    }
    
    private func setupTextUI() {
        textLabel?.font = UIFont.preferredFont(forTextStyle: .body)
        detailTextLabel?.font = UIFont.preferredFont(forTextStyle: .body)
    }
    
    override func prepareForReuse() {
        super.prepareForReuse()
        textLabel?.text = ""
        detailTextLabel?.text = ""
        accessoryView = nil
    }
    
    func newBuyButton() -> UIButton {
        let button = UIButton(type: .system)
        button.tintColor = ColorPalette.signature
        button.setTitle(LocalizationConstants.buy, for: .normal)
        button.addTarget(self, action: #selector(ProductCell.buyButtonTapped(_:)), for: .touchUpInside)
        button.sizeToFit()
        return button
    }
    
    @objc func buyButtonTapped(_ sender: AnyObject) {
        guard let product = product else { return }
        buyButtonHandler?(product)
    }
}
