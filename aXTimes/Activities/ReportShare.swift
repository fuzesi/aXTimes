import UIKit

struct ReportShare {
    let data: Data
    let filename: String
    let recipient: String
    let subject: String
    let body: String

    init(data: Data, filename: String, recipient: String, subject: String, body: String) {
        self.data = data
        // Week labels contain a slash (e.g. 1/2025). Only the filename needs escaping.
        self.filename = filename.replacingOccurrences(of: "/", with: "-")
        self.recipient = recipient
        self.subject = subject
        self.body = body
    }

    struct Attachment {
        let report: ReportShare
        let url: URL

        fileprivate init(_ report: ReportShare) throws {
            self.report = report
            let files = FileManager.default
            let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            url = directory.appendingPathComponent(report.filename)
            try files.createDirectory(at: directory, withIntermediateDirectories: false)
            do {
                try report.data.write(to: url, options: .atomic)
            } catch {
                try? files.removeItem(at: directory)
                throw error
            }
        }

        func remove() {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }

        var items: [Any] {
            [url, report.data, String(decoding: report.data, as: UTF8.self)]
        }

        func matches(_ items: [Any]) -> Bool {
            items.contains { ($0 as? URL) == url }
        }
    }

    func writeAttachment() throws -> Attachment { try Attachment(self) }

    @MainActor
    func makeSheet(anchor: UIBarButtonItem?) throws -> UIActivityViewController {
        let file = try writeAttachment()
        let sheet = UIActivityViewController(activityItems: file.items, applicationActivities: [
            AXActivityMail(file: file), AXActivityMessages(file: file)
        ])
        sheet.excludedActivityTypes = [.mail, .message, .postToFacebook, .postToTwitter, .postToWeibo, .print,
                                       .saveToCameraRoll, .postToTencentWeibo, .postToFlickr, .assignToContact,
                                       .addToReadingList, .airDrop]
        sheet.popoverPresentationController?.barButtonItem = anchor
        sheet.completionWithItemsHandler = { _, _, _, _ in file.remove() }
        return sheet
    }
}

// UIActivity's synchronous callbacks are not actor-isolated. Keep the mutable
// presentation state on the main actor and use a weak link back to UIKit.
@MainActor
final class ReportComposer {
    weak var activity: ReportActivity?
    private var current: UIViewController?

    func controller() -> UIViewController? {
        if let current { return current }
        current = activity?.makeComposer()
        return current
    }

    func finish(_ id: ObjectIdentifier, success: Bool) {
        guard let current, ObjectIdentifier(current) == id else { return }
        self.current = nil
        activity?.activityDidFinish(success)
    }
}

class ReportActivity: UIActivity {
    let file: ReportShare.Attachment
    private let available: Bool
    private let presentation: ReportComposer

    @MainActor
    init(file: ReportShare.Attachment, available: Bool) {
        self.file = file
        self.available = available
        presentation = ReportComposer()
        super.init()
        presentation.activity = self
    }

    override func canPerform(withActivityItems items: [Any]) -> Bool {
        available && file.matches(items)
    }

    @MainActor func makeComposer() -> UIViewController? { nil }

    override var activityViewController: UIViewController? {
        guard available, Thread.isMainThread else { return nil }
        let state = presentation
        return MainActor.assumeIsolated { state.controller() }
    }

    func finish(_ controller: UIViewController, success: Bool) {
        let id = ObjectIdentifier(controller)
        let state = presentation
        Task { @MainActor in state.finish(id, success: success) }
    }
}
