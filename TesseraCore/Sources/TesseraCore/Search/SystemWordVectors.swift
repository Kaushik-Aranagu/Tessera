import Foundation
#if canImport(NaturalLanguage)
    import NaturalLanguage

    /// Apple's word model for English, already on the phone: nothing is downloaded or sent.
    public final class SystemWordVectors: WordVectors {
        private let model: NLEmbedding

        public init?() {
            guard let model = NLEmbedding.wordEmbedding(for: .english) else { return nil }
            self.model = model
        }

        public func vector(for word: String) -> [Double]? {
            model.vector(for: word)
        }
    }
#else
    /// Off Apple's systems there is no model, so nothing is found by meaning.
    public final class SystemWordVectors: WordVectors {
        public init?() {
            nil
        }

        public func vector(for _: String) -> [Double]? {
            nil
        }
    }
#endif
