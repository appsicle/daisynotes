// swiftc -parse-as-library blood/src/native/Discovery.swift blood/tests/DiscoveryTests.swift -o /tmp/daisy-tests
import Foundation
import FoundationModels

@main struct DiscoveryTests {
    static func main() async throws {
        precondition(grounded("camera aperture size", in: "A camera. What size?"))
        precondition(!grounded("railway timetables", in: "I fixed my camera"))
        precondition(validSearch("private@example.org data", context: "hello").isEmpty)
        precondition(validSearch("a full sentence", context: "A full sentence.").isEmpty)
        precondition(validSearch("camera aperture size", context: "I made a camera.") == "camera aperture size")
        precondition(!subjects("I want to repair a vintage camera lens").isEmpty)
        // Optional local evaluation. No Exa requests or user notes.
        guard CommandLine.arguments.contains("--live") else { return }
        guard #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable else {
            print("Apple Intelligence unavailable")
            return
        }
        let question = "what is there to do in miami"
        let initial = try await searchPhrase(question, previous: "")
        precondition(initial.localizedCaseInsensitiveContains("miami"))
        let refined = try await searchPhrase(question + "\nrestaurants", previous: initial)
        precondition(refined.localizedCaseInsensitiveContains("miami") && refined != initial)
        print(initial, "->", refined)
        let start = "I have a pinhole camera made from a tea tin."
        let first = try await searchPhrase(start, previous: "")
        for (text, prior) in [
            (start, ""),
            (start + "\nI'm still thinking about it", first),
            (start + "\nHow big should the hole be?", first),
            (start + "\nI need to find a jazz club in Osaka", first),
            ("Apparently there’s a Series B coming\nnot sure im ready for that\nhowever its gonna happen", ""),
            ("I love watching the monarchs in our garden.\nWhere do they go in October?", ""),
            ("idk whatever", ""),
            ("I miss Sam", "")
        ] {
            let begin = Date()
            let phrase = try await searchPhrase(text, previous: prior)
            print(String(format: "%.2fs", Date().timeIntervalSince(begin)), phrase.isEmpty ? "(skip)" : phrase)
        }
    }
}
