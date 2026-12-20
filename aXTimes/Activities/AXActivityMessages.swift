import UIKit
import MessageUI

@objc(AXActivityMessages)
final class AXActivityMessages: ReportActivity, MFMessageComposeViewControllerDelegate {
    @MainActor
    init(file: ReportShare.Attachment) {
        super.init(file: file, available: MFMessageComposeViewController.canSendText() && MFMessageComposeViewController.canSendAttachments())
    }

    override var activityType: UIActivity.ActivityType? { UIActivity.ActivityType("AXActivityMessages") }
    override var activityTitle: String? { "Message".localized }
    override var activityImage: UIImage? { UIImage(named: "messages_activity.png") }

    @MainActor
    override func makeComposer() -> UIViewController? {
        guard MFMessageComposeViewController.canSendText() && MFMessageComposeViewController.canSendAttachments() else { return nil }
        let message = MFMessageComposeViewController()
        guard message.addAttachmentData(file.report.data, typeIdentifier: "public.data", filename: file.report.filename) else {
            return nil
        }
        let bar = message.navigationBar
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = ColorPalette.signature
        appearance.titleTextAttributes = [.foregroundColor: UIColor.white]
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = appearance
        bar.compactAppearance = appearance
        bar.tintColor = .white
        message.messageComposeDelegate = self
        return message
    }

    static func completed(_ result: MessageComposeResult) -> Bool { result == .sent }

    func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                      didFinishWith result: MessageComposeResult) {
        finish(controller, success: Self.completed(result))
    }
}
