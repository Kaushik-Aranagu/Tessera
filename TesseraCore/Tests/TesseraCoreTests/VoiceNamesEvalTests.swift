#if os(macOS)
    import AVFoundation
    import Foundation
    import Speech
    @testable import TesseraCore
    @testable import TesseraTess
    import Testing

    /// Both of Apple's transcribers on the same made-up voices, with and without the hints, then with names put right.
    /// Free and on this Mac only: `scripts/ai/voice-names.sh`. Never part of the normal run.
    @MainActor
    @Suite("Voice names, live", .enabled(if: ProcessInfo.processInfo.environment["TESSERA_VOICE_AUDIO"] != nil))
    struct VoiceNamesEvalTests {
        struct Line: Codable {
            let say: String
            let names: [String]
            let numbers: [String]
        }

        struct Heard: Codable {
            let voice: String, way: String, said: String, heard: String, fixed: String
            let names: Int, namesRight: Int, namesFixed: Int, numbersRight: Bool, changedOther: Bool, seconds: Double
        }

        static let ways = ["speech", "speech+hints", "dictation", "dictation+hints"]

        @Test func bothTranscribers() async throws {
            let folder = try URL(fileURLWithPath: #require(ProcessInfo.processInfo.environment["TESSERA_VOICE_AUDIO"]))
            let lines = try JSONDecoder().decode(
                [Line].self,
                from: Data(contentsOf: folder.appending(path: "lines.json"))
            )
            let lexicon = VoiceLexiconTests.everything()
            let hints = Self.hints(lines)
            var out: [Heard] = []
            let voices = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !$0.contains(".") }
                .sorted()
            try #require(!voices.isEmpty)
            for voice in voices {
                let locale = Locale(identifier: voice.hasSuffix("IN") ? "en_IN" : "en_US")
                for (index, line) in lines.enumerated() {
                    let file = folder.appending(path: "\(voice)/\(index).wav")
                    for way in Self.ways {
                        let clock = ContinuousClock.now
                        let heard = try await Self.transcribe(file, way: way, locale: locale, hints: hints)
                        let took = clock.duration(to: .now) / .seconds(1)
                        let fixed = lexicon.resolve(heard)
                        out.append(Heard(voice: voice, way: way, said: line.say, heard: heard, fixed: fixed,
                                         names: line.names.count, namesRight: Self.right(line.names, in: heard),
                                         namesFixed: Self.right(line.names, in: fixed),
                                         numbersRight: Self.numbers(heard) == line.numbers,
                                         changedOther: line.names.isEmpty && fixed != heard, seconds: took))
                    }
                }
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(out).write(to: folder.appending(path: "results.json"))
        }

        /// The names in the sentences among others he might have, up to Apple's limit.
        static func hints(_ lines: [Line]) -> [String] {
            var seen: Set<String> = []
            return Array((lines.flatMap(\.names) + ExerciseLibrary.seeds.map(\.name))
                .filter { seen.insert($0.lowercased()).inserted }.prefix(VoiceLexicon.hintLimit))
        }

        static func right(_ names: [String], in text: String) -> Int {
            let words = " " + VoiceLexicon.words(text).joined(separator: " ") + " "
            return names.count { words.contains(" " + VoiceLexicon.words($0).joined(separator: " ")) }
        }

        static func numbers(_ text: String) -> [String] {
            TessSpoken.numbers(text).matches(of: /\d+(?:\.\d+)?/).map { String($0.output) }
        }

        static func transcribe(_ url: URL, way: String, locale: Locale, hints: [String]) async throws -> String {
            let context = AnalysisContext()
            if way.hasSuffix("hints") {
                context.contextualStrings[.general] = hints
            }
            if way.hasPrefix("speech") {
                let module = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                               attributeOptions: [])
                return try await run(module, on: url, context: context) {
                    module.results.map { String($0.text.characters) }
                }
            }
            let module = DictationTranscriber(locale: locale, contentHints: [.shortForm], transcriptionOptions: [],
                                              reportingOptions: [], attributeOptions: [])
            return try await run(module, on: url, context: context) { module.results.map { String($0.text.characters) }
            }
        }

        static func run<S: AsyncSequence & Sendable>(_ module: any SpeechModule, on url: URL, context: AnalysisContext,
                                                     results: () -> S) async throws -> String where S.Element == String
        {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                try await request.downloadAndInstall()
            }
            let analyzer = SpeechAnalyzer(modules: [module])
            try await analyzer.setContext(context)
            let words = results()
            let heard = Task {
                var text = ""
                for try await part in words {
                    text += part
                }
                return text
            }
            let last = try await analyzer.analyzeSequence(from: AVAudioFile(forReading: url))
            if let last {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            return try await heard.value.trimmingCharacters(in: .whitespaces)
        }
    }
#endif
