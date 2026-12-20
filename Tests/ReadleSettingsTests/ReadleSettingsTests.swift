import Foundation
import ReadleModel
import Testing

@testable import ReadleSettings

@Test
@MainActor
func settingBindingUpdatesTheVisiblePreference() throws {
    let suite = "ReadleSettingsTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("ReadleSettingsTests-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    let services = AppServices(
        store: try ReadleStore(path: databaseURL.path),
        dictionary: nil,
        makeModel: LLMBackend.factory,
        speech: SpeechService(),
        transcription: nil,
        sources: SourceFetcher(),
        secrets: SecretStore(service: suite),
        defaults: defaults,
        clock: SystemClock(),
        calendar: .current
    )
    let model = ReadleAppModel(services: services)
    let binding = model.setting(\.dailyArticleEnabled)

    #expect(binding.wrappedValue)
    binding.wrappedValue = false

    #expect(!model.settings.dailyArticleEnabled)
}
