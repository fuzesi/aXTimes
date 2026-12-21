import UIKit

@MainActor @objc protocol AXNoteViewControllerProtocol: NSObjectProtocol {
    func doneChangingComment(_ comment: String?)
}

@objc(AXNoteViewController)
final class AXNoteViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    @objc var textToDisplay: String?
    @objc weak var delegate: AXNoteViewControllerProtocol?
    @IBOutlet private weak var noteSegmentedControl: UISegmentedControl!
    @IBOutlet private weak var textView: UITextView!
    @IBOutlet private weak var tableView: UITableView!

    var store: AXDataStore = AXDataStore.sharedInstance()
    private enum List: Int, CaseIterable { case frequent = 1, all }
    private var selectedList: List? { List(rawValue: noteSegmentedControl.selectedSegmentIndex) }
    private let limit: UInt = 30
    private var rows: [List: [Comment]] = [:]
    private var totals: [List: UInt] = [:]
    private lazy var clearButton = UIBarButtonItem(image: UIImage(systemName: "eraser")?.withTintColor(DetailPalette.teal, renderingMode: .alwaysOriginal), style: .plain,
                                                   target: self, action: #selector(clear))

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Comment".localized
        SettingsStyle.navigation(navigationItem)
        clearButton.accessibilityLabel = "Clear".localized
        view.backgroundColor = DetailPalette.canvas
        textView.backgroundColor = .white
        textView.layer.cornerRadius = 18
        textView.layer.cornerCurve = .continuous
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)
        textView.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: ReportStyle.light(17))
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = DetailPalette.ink
        textView.tintColor = DetailPalette.teal
        textView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12).isActive = true
        textView.text = textToDisplay
        noteSegmentedControl.selectedSegmentTintColor = DetailPalette.teal
        noteSegmentedControl.setTitleTextAttributes([.foregroundColor: DetailPalette.ink], for: .normal)
        noteSegmentedControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
        for (index, key) in ["Current_segment", "Frequent_segment", "All_segment"].enumerated() {
            noteSegmentedControl.setTitle(key.localized, forSegmentAt: index)
        }
        noteSegmentedControl.selectedSegmentIndex = 0
        switch Locale.preferredLanguages.first {
        case "sv": noteSegmentedControl.setWidth(132, forSegmentAt: 1)
        case "ru": noteSegmentedControl.apportionsSegmentWidthsByContent = true
        default: break
        }
        ReportStyle.configure(tableView)
        tableView.delegate = self
        tableView.dataSource = self
        let id = "AXStandardTableViewCell"
        tableView.register(UINib(nibName: id, bundle: nil), forCellReuseIdentifier: id)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        updateView()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        totals = [.all: store.getCountCommentsAll(), .frequent: store.getCountCommentsFrequent()]
        for list in List.allCases { rows[list] = page(list, offset: 0) }
        if selectedList != nil { tableView.reloadData() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        view.endEditing(true)
        delegate?.doneChangingComment(((textView.text ?? "") as NSString).trim())
    }

    @IBAction private func cancelAction(_ sender: Any) {
        view.endEditing(true)
        presentingViewController?.dismiss(animated: true)
    }

    @IBAction private func noteSegmentedControlAction(_ sender: Any) { updateView() }

    @objc private func clear() { textView.text = "" }

    private func updateView() {
        let editingText = selectedList == nil
        textView.isHidden = !editingText
        tableView.isHidden = editingText
        navigationItem.rightBarButtonItem = editingText ? clearButton : nil
        if editingText {
            textView.becomeFirstResponder()
        } else {
            textView.resignFirstResponder()
            tableView.reloadData()
        }
    }

    private func page(_ list: List, offset: UInt) -> [Comment] {
        let result = list == .frequent
            ? store.getCommentsFrequent(withLimit: limit, withOffset: offset)
            : store.getCommentsAll(withLimit: limit, withOffset: offset)
        return result ?? []
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        selectedList.flatMap { rows[$0]?.count } ?? 0
    }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "AXStandardTableViewCell", for: path)
        guard let item = cell as? AXStandardTableViewCell, let list = selectedList else { return cell }
        item.backgroundColor = .white
        SettingsStyle.label(item.customTextLabel)
        item.customTextLabel.text = rows[list]?[path.row].commentText
        item.customDetailTextLabel.text = ""
        return item
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt path: IndexPath) {
        guard let list = selectedList, let count = rows[list]?.count, path.row + 1 == count,
              let total = totals[list], total != NSNotFound, count < total else { return }
        let more = page(list, offset: UInt(count))
        guard !more.isEmpty else { return }
        rows[list]?.append(contentsOf: more)
        tableView.reloadData()
    }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? { UIView() }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        guard let list = selectedList, let items = rows[list], items.indices.contains(path.row) else { return }
        textToDisplay = items[path.row].commentText
        textView.text = textToDisplay
        noteSegmentedControl.selectedSegmentIndex = 0
        updateView()
    }
}
