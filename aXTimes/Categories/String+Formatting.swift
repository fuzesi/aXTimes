import Foundation

extension String {
    func append(withWhiteSpace suffix: String) -> String {
        self + " " + suffix
    }
}

extension NSString {
    @objc func trim() -> String {
        let text = NSMutableString(string: self as String)
        CFStringTrimWhitespace(text as CFMutableString)
        return text as String
    }

    @objc(appendStringWithWhiteSpace:)
    func appendingSpace(_ suffix: String?) -> String {
        (self as String).append(withWhiteSpace: suffix ?? "(null)")
    }

    @objc func numberOfLines() -> UInt {
        // Each newline character counts separately, including both halves of CRLF.
        UInt(components(separatedBy: .newlines).count)
    }
}
