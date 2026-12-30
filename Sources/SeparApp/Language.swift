import SeparCore
import SwiftUI

enum Language: String, CaseIterable, Identifiable {
    case fa, en

    var id: String { rawValue }
    var name: String { self == .fa ? "فارسی" : "English" }
    var other: Language { self == .fa ? .en : .fa }
    var layoutDirection: LayoutDirection { self == .fa ? .rightToLeft : .leftToRight }

    /// Both translations sit side by side at the point of use, so neither can be forgotten.
    func callAsFunction(_ fa: String, _ en: String) -> String { self == .fa ? fa : en }

    func describe(_ error: Error) -> String {
        switch error as? DNSError {
        case .cancelled: return self("تغییر لغو شد.", "The change was cancelled.")
        case .noServices: return self("هیچ اتصال شبکه‌ای پیدا نشد.", "No network connection was found.")
        case .notApplied(let names):
            return self("تغییر روی این اتصال‌ها انجام نشد: " + names.joined(separator: "، "),
                        "These connections could not be changed: " + names.joined(separator: ", "))
        case .command(let message):
            return self("خطای سیستم: ", "System error: ") + message.trimmingCharacters(in: .whitespacesAndNewlines)
        case .serverUnreachable:
            return self("این سرور جواب نداد و تنظیمات سیستم تغییری نکرد. شاید شبکه آن را بسته باشد؛ سرور دیگری را امتحان کنید.",
                        "This server didn't answer, so your settings were not changed. Your network may be blocking it. Try another server.")
        case .mixedServers:
            return self("هر دو آدرس باید از نوع IP باشند، یا هر دو رمزنگاری‌شده.", "Both addresses must be IPs, or both must be encrypted.")
        case nil: return error.localizedDescription
        }
    }
}
