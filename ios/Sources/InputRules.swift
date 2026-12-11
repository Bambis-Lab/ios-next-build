import Foundation
enum InputRules {
    static func repetitions(_ text: String) -> Int? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int(cleaned), (1...999).contains(value) else { return nil }
        return value
    }
    static func decimal(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.range(of: #"^\d+(?:[.,]\d+)?$"#, options: .regularExpression) != nil,
              let value = Double(cleaned.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, (0...100_000).contains(value) else { return nil }
        return value
    }
}
