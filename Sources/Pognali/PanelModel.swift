import Combine
import Foundation

struct DisplayedHint: Equatable {
    let move: String
    let continuation: String
}

enum BoardHintStyle: String {
    case squares, arrows
}

@MainActor
final class PanelModel: ObservableObject {
    enum Disclosure { case settings, levels }

    private let defaults: UserDefaults
    // The old playLevel key stored Elo band indices.
    private static let playLevelKey = "stockfishSkillLevel"
    private static let hintStyleKey = "boardHintStyle"
    @Published var statusTitle = "Find the board"
    @Published var statusDetail = ""
    @Published var canAnalyze = false
    @Published var analysisEnabled = false
    @Published var evaluationPending = true
    @Published var evaluation: PositionEvaluation?
    @Published var hint: DisplayedHint?
    @Published var disclosure: Disclosure?
    @Published var playLevel: PlayLevel {
        didSet { defaults.set(playLevel.rawValue, forKey: Self.playLevelKey) }
    }
    @Published var hintStyle: BoardHintStyle {
        didSet { defaults.set(hintStyle.rawValue, forKey: Self.hintStyleKey) }
    }
    @Published var showEvaluation = UserDefaults.standard.object(forKey: "showEvaluation") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showEvaluation, forKey: "showEvaluation") }
    }
    @Published var transparency = UserDefaults.standard.double(forKey: "panelTransparency") {
        didSet { UserDefaults.standard.set(transparency, forKey: "panelTransparency") }
    }
    @Published var permissionNeeded = false
    @Published var manualSelectionAvailable = false
    @Published var usingManualSelection = false
    @Published var fenImportAvailable = false

    var requestPermission: () -> Void = {}
    var selectBoard: () -> Void = {}
    var resumeAutomaticDetection: () -> Void = {}
    var pastePosition: () -> Void = {}

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        playLevel = (defaults.object(forKey: Self.playLevelKey) as? Int)
            .flatMap(PlayLevel.init(rawValue:)) ?? .highest
        hintStyle = defaults.string(forKey: Self.hintStyleKey)
            .flatMap(BoardHintStyle.init(rawValue:)) ?? .squares
    }

    func toggleDisclosure(_ selection: Disclosure) {
        disclosure = disclosure == selection ? nil : selection
    }
}
