import Foundation

public struct ArgyllCMSProbeChoice: Equatable, Sendable {
    public let index: Int
    public let title: String

    public init(index: Int, title: String) {
        self.index = index
        self.title = title
    }
}

public enum ArgyllCMSProbeParser {
    public static func parseChoices(
        _ output: String,
        preferredKeywords: [String]
    ) -> [ArgyllCMSProbeChoice] {
        let regex = try? NSRegularExpression(
            pattern: #"^\s*(\d+)\s*=\s*['"]?(.+?)['"]?\s*$"#,
            options: [.anchorsMatchLines]
        )
        guard let regex else { return [] }
        let range = NSRange(output.startIndex..<output.endIndex, in: output)
        let all = regex.matches(in: output, range: range).compactMap {
            match -> ArgyllCMSProbeChoice? in
            guard
                let indexRange = Range(match.range(at: 1), in: output),
                let titleRange = Range(match.range(at: 2), in: output),
                let index = Int(output[indexRange])
            else {
                return nil
            }
            return ArgyllCMSProbeChoice(
                index: index,
                title: String(output[titleRange])
                    .trimmingCharacters(in: CharacterSet(charactersIn: " \t'\""))
            )
        }
        let preferred = all.filter { choice in
            preferredKeywords.contains { keyword in
                choice.title.localizedCaseInsensitiveContains(keyword)
            }
        }
        let chosen = preferred.isEmpty ? all : preferred
        var seen = Set<Int>()
        return chosen.filter { seen.insert($0.index).inserted }
    }
}
