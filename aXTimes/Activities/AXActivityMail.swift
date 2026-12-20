import UIKit
import MessageUI

@objc(AXActivityMail)
final class AXActivityMail: ReportActivity, MFMailComposeViewControllerDelegate {
    @MainActor
    init(file: ReportShare.Attachment) {
        super.init(file: file, available: MFMailComposeViewController.canSendMail())
    }

    override var activityType: UIActivity.ActivityType? { UIActivity.ActivityType("AXActivityMail") }
    override var activityTitle: String? { "Mail".localized }
    override var activityImage: UIImage? { UIImage(named: "mail_activity.png") }

    @MainActor
    override func makeComposer() -> UIViewController? {
        guard MFMailComposeViewController.canSendMail() else { return nil }
        let report = file.report
        let mail = MFMailComposeViewController()
        mail.navigationBar.tintColor = .white
        if !report.recipient.isEmpty { mail.setToRecipients([report.recipient]) }
        mail.setSubject(report.subject)
        mail.setMessageBody(report.body, isHTML: false)
        mail.addAttachmentData(report.data, mimeType: "text/csv", fileName: report.filename)
        mail.mailComposeDelegate = self
        return mail
    }

    static func completed(_ result: MFMailComposeResult, error: Error?) -> Bool {
        error == nil && (result == .sent || result == .saved)
    }

    func mailComposeController(_ controller: MFMailComposeViewController,
                               didFinishWith result: MFMailComposeResult, error: Error?) {
        finish(controller, success: Self.completed(result, error: error))
    }
}
