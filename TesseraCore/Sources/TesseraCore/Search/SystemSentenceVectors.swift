import Foundation
#if canImport(NaturalLanguage)
    import NaturalLanguage

    /// Apple's sentence model for English, already on the phone: nothing is downloaded or sent. Apple names it, not the
    /// contextual one, for comparing meanings.
    public final class SystemSentenceVectors: SentenceVectors {
        private let model: NLEmbedding

        public init?() {
            guard let model = NLEmbedding.sentenceEmbedding(for: .english) else { return nil }
            self.model = model
        }

        public func vector(for text: String) -> [Double]? {
            model.vector(for: text)
        }
    }
#else
    /// Off Apple's systems there is no model, so only words are searched.
    public final class SystemSentenceVectors: SentenceVectors {
        public init?() {
            nil
        }

        public func vector(for _: String) -> [Double]? {
            nil
        }
    }
#endif
