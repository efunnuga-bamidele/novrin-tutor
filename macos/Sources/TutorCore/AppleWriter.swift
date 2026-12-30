import Foundation
import FoundationModels

public enum Writers {
    /// Apple's model on this Mac, or something that says why there is none.
    public static func system() -> any Writer { if #available(macOS 26, *) { AppleWriter() } else { NoWriter(state: .oldSystem) } }
}
public struct NoWriter: Writer {
    public let state: ModelState
    public init(state: ModelState) { self.state = state }
    public func write(_ request: Request) -> AsyncThrowingStream<String, any Error> { AsyncThrowingStream { $0.finish(throwing: WriterError.unavailable(state)) } }
}

/// The only model in this app: `SystemLanguageModel` works on the device, without a network.
@available(macOS 26, *)
struct AppleWriter: Writer {
    var state: ModelState {
        switch SystemLanguageModel.default.availability {
        case .available: .ready
        case .unavailable(.appleIntelligenceNotEnabled): .switchedOff
        case .unavailable(.deviceNotEligible): .notPossible
        case .unavailable: .notReady
        }
    }
    func write(_ request: Request) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { out in
            let work = Task.detached {
                do {
                    let s = state
                    guard s == .ready else { throw WriterError.unavailable(s) }
                    // No tools, and nothing from before: the answer is all that can happen
                    let session = LanguageModelSession(model: SystemLanguageModel(guardrails: .permissiveContentTransformations), tools: [], instructions: request.instructions)
                    let options = GenerationOptions(maximumResponseTokens: request.longest)
                    if let f = request.form {
                        let schema = try GenerationSchema(root: Self.schema(f), dependencies: [])
                        for try await piece in session.streamResponse(to: request.prompt, schema: schema, options: options) { out.yield(piece.rawContent.jsonString) }
                    } else { for try await piece in session.streamResponse(to: request.prompt, options: options) { out.yield(piece.content) } }
                    out.finish()
                } catch { out.finish(throwing: Self.meaning(error)) }
            }
            out.onTermination = { _ in work.cancel() }
        }
    }
    private static func schema(_ f: Form) -> DynamicGenerationSchema {
        switch f {
        case .text: DynamicGenerationSchema(type: String.self)
        case .list(let x, let a, let b): DynamicGenerationSchema(arrayOf: schema(x), minimumElements: a, maximumElements: b)
        case .object(let n, let p): DynamicGenerationSchema(name: n, properties: p.map { .init(name: $0.name, description: $0.about, schema: schema($0.form)) })
        }
    }
    /// macOS 27 has new errors, macOS 26 throws the old ones.
    static func meaning(_ error: any Error) -> any Error {
        if error is CancellationError || error is WriterError { return error }
        if #available(macOS 27, *) {
            switch error {
            case LanguageModelError.contextSizeExceeded: return WriterError.tooLong
            case LanguageModelError.guardrailViolation, LanguageModelError.refusal: return WriterError.refused
            case LanguageModelError.unsupportedLanguageOrLocale: return WriterError.language
            case LanguageModelError.rateLimited, LanguageModelError.timeout: return WriterError.busy
            case SystemLanguageModel.Error.assetsUnavailable: return WriterError.unavailable(.notReady)
            default: return older(error)
            }
        }
        return older(error)
    }
    @available(macOS, deprecated: 27)
    private static func older(_ error: any Error) -> any Error {
        switch error as? LanguageModelSession.GenerationError {
        case .exceededContextWindowSize: WriterError.tooLong
        case .guardrailViolation, .refusal: WriterError.refused
        case .unsupportedLanguageOrLocale: WriterError.language
        case .rateLimited, .concurrentRequests: WriterError.busy
        case .assetsUnavailable: WriterError.unavailable(.notReady)
        case .decodingFailure: WriterError.useless
        default: WriterError.other(error.localizedDescription)
        }
    }
}
