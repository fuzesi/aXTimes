//
//  DisplayClientTableViewController.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 02/09/16.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import UIKit

private enum FirstSectionRowIndex: Int {
    case name = 0
    case code
    case description
    case email
    case phone
    case count
}

class DisplayClientTableViewController: UITableViewController {

    @objc var customer: Customer?

    private let standardIdentifier = "AXStandardTableViewCell"
    private let colorRightSideIdentifier = String(describing: ColorRightSideTableViewCell.self)
    private let projectCellIdentifier = String(describing: ColorProjectListTableViewCell.self)

    override init(style: UITableView.Style) {
        super.init(style: .insetGrouped)
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)
        title = NSLocalizedString("Client Details", comment: "")

        let editButton = UIBarButtonItem(barButtonSystemItem: .edit,
                                         target: self,
                                         action: #selector(edit))
        navigationItem.rightBarButtonItem = editButton
        navigationItem.rightBarButtonItem?.tintColor = DetailPalette.teal
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44.0
        tableView.register(UINib(nibName: standardIdentifier, bundle: nil),
                           forCellReuseIdentifier: standardIdentifier)
        tableView.register(UINib(nibName: colorRightSideIdentifier, bundle: nil),
                           forCellReuseIdentifier: colorRightSideIdentifier)
        tableView.register(UINib(nibName: projectCellIdentifier, bundle: nil),
                           forCellReuseIdentifier: projectCellIdentifier)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        return 2
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 {
            return FirstSectionRowIndex.count.rawValue
        } else {
            return customer?.projects?.count ?? 0
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            if indexPath.row == FirstSectionRowIndex.name.rawValue {
                // swiftlint:disable force_cast
                let colorCell = tableView.dequeueReusableCell(withIdentifier: colorRightSideIdentifier,
                                                              for: indexPath) as! ColorRightSideTableViewCell
                colorCell.selectionStyle = .none
                EntryEditorStyle.labels(colorCell.customTextLabel, colorCell.customDetailTextLabel, active: false)
                colorCell.customTextLabel.text = LocalizationConstants.name
                colorCell.customDetailTextLabel.text = customer?.displayName
                colorCell.colorView.backgroundColor = customer?.color
                return colorCell
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: standardIdentifier, for: indexPath)
            guard let item = cell as? AXStandardTableViewCell else { return cell }
            EntryEditorStyle.labels(item.customTextLabel, item.customDetailTextLabel, active: false)
            switch FirstSectionRowIndex(rawValue: indexPath.row) {
            case .code:
                item.customTextLabel.text = LocalizationConstants.code
                item.customDetailTextLabel.text = customer?.code
            case .description:
                item.customTextLabel.text = LocalizationConstants.description
                item.customDetailTextLabel.text = customer?.notes
            case .email:
                item.customTextLabel.text = LocalizationConstants.email
                item.customDetailTextLabel.text = customer?.email
            case .phone:
                item.customTextLabel.text = LocalizationConstants.phone
                item.customDetailTextLabel.text = customer?.phone
            default: break
            }
            return item
        } else {
            // swiftlint:disable force_cast
            let projectCell = tableView.dequeueReusableCell(withIdentifier: projectCellIdentifier,
                                                            for: indexPath) as! ColorProjectListTableViewCell
            projectCell.selectionStyle = .none
            if let project = customer?.sortedProjects[indexPath.row] {
                projectCell.setProject(project)
            }
            return projectCell
        }
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return nil
        case 1:
            return LocalizationConstants.projects
        default:
            return nil
        }
    }

    // MARK: - private methods

    @objc private func edit() {
        let editCustomerTableViewController = AXEditCustomerTableViewController()
        editCustomerTableViewController.customer = customer
        editCustomerTableViewController.newCustomer = false

        let navigationController = UINavigationController(rootViewController: editCustomerTableViewController)

        self.present(navigationController,
                     animated: true,
                     completion: nil)
    }
}
