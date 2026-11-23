import Combine
import Foundation

struct DisplayedHint: Equatable {
    let move: String
    let evaluation: String?
    let continuation: String
}

@MainActor
final class PanelModel: ObservableObject {
    @Published var displayName = "Pognali"
    @Published var statusTitle = "Find the board"
    @Published var statusDetail = ""
    @Published var canAnalyze = false
    @Published var analysisEnabled = false
    @Published var hint: DisplayedHint?
    @Published var menuOpen = false
    @Published var showEvaluation = UserDefaults.standard.object(forKey: "showEvaluation") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showEvaluation, forKey: "showEvaluation") }
    }
    @Published var transparency = UserDefaults.standard.double(forKey: "panelTransparency") {
        didSet { UserDefaults.standard.set(transparency, forKey: "panelTransparency") }
    }
    @Published var permissionNeeded = false
    @Published var sharedWindowActive = false
    @Published var manualSelectionAvailable = false
    @Published var usingManualSelection = false
    @Published var fenImportAvailable = false

    var requestPermission: () -> Void = {}
    var selectBoard: () -> Void = {}
    var resumeAutomaticDetection: () -> Void = {}
    var pastePosition: () -> Void = {}
}
