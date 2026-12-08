import Foundation

/// The speech models that the user can select in Settings, to compare them.
enum SpeechModel: String, CaseIterable, Identifiable {
    case parakeetV3
    case parakeetUltra
    case cohereNano
    case apple

    private static let defaultsKey = "speechModel"

    var id: Self { self }

    var title: String {
        switch self {
        case .parakeetV3: "Parakeet v3"
        case .parakeetUltra: "Parakeet Ultra"
        case .cohereNano: "Cohere Transcribe 2.0 Nano"
        case .apple: "Apple"
        }
    }

    /// The model that the user selected. Parakeet v3 if there is no selection.
    static var stored: SpeechModel {
        get { model(storedValue: UserDefaults.standard.string(forKey: defaultsKey)) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    static func model(storedValue: String?) -> SpeechModel {
        storedValue.flatMap(SpeechModel.init(rawValue:)) ?? .parakeetV3
    }
}
