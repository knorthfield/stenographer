import AVFoundation
import FluidAudio
import Foundation
import Speech

/// Speech to text with the model that the user selected. The default is Parakeet TDT 0.6B v3
/// (25 European languages, detected automatically).
actor Transcriber {
    private enum Engine {
        case parakeet(AsrManager)
        case cohere(CoherePipeline, CoherePipeline.LoadedModels)
        case apple(Locale)
    }

    private var engine: Engine?

    /// Downloads the model on first use (about 500 MB), then loads it from the cache.
    func load(_ model: SpeechModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        engine = nil
        switch model {
        case .parakeetV3: engine = .parakeet(try await Self.parakeet(.v3, progress: progress))
        case .parakeetUltra: engine = .parakeet(try await Self.parakeet(.ultra, progress: progress))
        case .cohereNano: engine = .cohere(CoherePipeline(), try await Self.cohereNanoModels(progress: progress))
        case .apple: engine = .apple(try await Self.appleLocale(progress: progress))
        }
        // Core ML prepares the model on its first prediction, which takes some seconds.
        // Do it now, not at the first dictation.
        _ = try await transcribe([Float](repeating: 0, count: 16_000))
    }

    /// `samples` are 16 kHz mono.
    func transcribe(_ samples: [Float]) async throws -> String {
        // FluidAudio refuses less than 0.3 s of audio. A press of 0.3 s can give fewer samples,
        // because the audio engine starts late, so pad to one second.
        let padded = samples + [Float](repeating: 0, count: max(0, 16_000 - samples.count))
        switch engine {
        case nil:
            throw TranscriberError.notLoaded
        case .parakeet(let manager):
            var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
            return try await manager.transcribe(padded, decoderState: &state).text
        case .cohere(let pipeline, let models):
            // No language: the model detects it, as Parakeet does.
            return try await pipeline.transcribeLong(
                audio: padded, models: models, language: nil, transcriptMode: .clean
            ).text
        case .apple(let locale):
            return try await Self.appleTranscription(of: padded, locale: locale)
        }
    }

    private static func parakeet(
        _ version: AsrModelVersion, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> AsrManager {
        let models = try await AsrModels.downloadAndLoad(version: version) { progress($0.fractionCompleted) }
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        return manager
    }

    private static func cohereNanoModels(
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CoherePipeline.LoadedModels {
        let repo = CohereAsrConfig.Model.transcribe2Nano.repo
        let folder = MLModelConfigurationUtils.defaultModelsDirectory(for: repo)
        return try await ModelHub.loadWithRecovery(
            repo,
            directory: MLModelConfigurationUtils.defaultModelsDirectory(),
            requiredFiles: ModelNames.CohereTranscribe.requiredModels,
            progressHandler: { progress($0.fractionCompleted) }
        ) {
            try await CoherePipeline.loadModels(
                encoderDir: folder, decoderDir: folder, vocabDir: folder, model: .transcribe2Nano)
        }
    }

    /// Apple's model does not detect the language, so it uses the language of the system.
    private static func appleLocale(progress: @escaping @Sendable (Double) -> Void) async throws -> Locale {
        guard SpeechTranscriber.isAvailable else { throw TranscriberError.appleModelNotAvailable }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else {
            throw TranscriberError.unsupportedLanguage
        }
        let module = SpeechTranscriber(locale: locale, preset: .transcription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            let observation = request.progress.observe(\.fractionCompleted) { installProgress, _ in
                progress(installProgress.fractionCompleted)
            }
            defer { observation.invalidate() }
            try await request.downloadAndInstall()
        }
        return locale
    }

    private static func appleTranscription(of samples: [Float], locale: Locale) async throws -> String {
        let module = SpeechTranscriber(locale: locale, preset: .transcription)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw TranscriberError.unsupportedLanguage
        }
        let input = AnalyzerInput(buffer: try buffer(of: samples, in: format))
        let analyzer = SpeechAnalyzer(modules: [module])
        async let text = module.results.reduce(into: "") { $0 += String($1.text.characters) }
        let (inputs, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        continuation.yield(input)
        continuation.finish()
        try await analyzer.analyzeSequence(inputs)
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        return try await text
    }

    /// Converts 16 kHz mono samples to the format that the analyzer wants.
    private static func buffer(of samples: [Float], in format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let sourceFormat = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let frameCount = AVAudioFrameCount(samples.count)
        guard let source = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: frameCount),
            let converter = AVAudioConverter(from: sourceFormat, to: format),
            let converted = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: AVAudioFrameCount(Double(samples.count) * format.sampleRate / 16_000) + 1)
        else { throw TranscriberError.audioConversionFailed }
        source.frameLength = frameCount
        samples.withUnsafeBufferPointer { source.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }

        var conversionError: NSError?
        var didGiveSource = false
        converter.convert(to: converted, error: &conversionError) { _, status in
            if didGiveSource {
                status.pointee = .endOfStream
                return nil
            }
            didGiveSource = true
            status.pointee = .haveData
            return source
        }
        if let conversionError { throw conversionError }
        return converted
    }
}

enum TranscriberError: LocalizedError {
    case notLoaded
    case appleModelNotAvailable
    case unsupportedLanguage
    case audioConversionFailed

    var errorDescription: String? {
        switch self {
        case .notLoaded: "The speech model is not loaded."
        case .appleModelNotAvailable: "The Apple speech model is not available on this Mac."
        case .unsupportedLanguage: "The Apple speech model does not support the language of this Mac."
        case .audioConversionFailed: "The audio could not be converted for the Apple speech model."
        }
    }
}
