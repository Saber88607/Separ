import SeparCore
import SwiftUI

@MainActor
final class ServerForm: ObservableObject {
    enum Problem { case invalid, mixed }

    @Published var name = ""
    @Published var primary = ""
    @Published var secondary = ""
    @Published private(set) var primaryError: Problem?
    @Published private(set) var secondaryError: Problem?

    /// Normalized addresses, or nil after setting the error next to the wrong field.
    func validate() -> [String]? {
        primaryError = nil
        secondaryError = nil
        let first = DNSEndpoint(primary), second = DNSEndpoint(secondary)
        let hasSecond = !secondary.trimmingCharacters(in: .whitespaces).isEmpty
        if first == nil { primaryError = .invalid }
        if hasSecond {
            if second == nil {
                secondaryError = .invalid
            } else if let first, let second, first.isEncrypted != second.isEncrypted {
                secondaryError = .mixed
            }
        }
        guard let first, primaryError == nil, secondaryError == nil else { return nil }
        guard hasSecond, let second, second != first else { return [first.description] }
        return [first.description, second.description]
    }
}
