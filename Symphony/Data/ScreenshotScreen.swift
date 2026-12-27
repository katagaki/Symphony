import SwiftUI

/// A screen staged for the App Store screenshots, from the `-ScreenshotScreen` launch argument
/// that `Assets/App Store/capture.sh` passes. Any of them starts the app in demo mode.
enum ScreenshotScreen: String {
    case apps
    case builds
    case accounts

    static var current: ScreenshotScreen? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "ScreenshotScreen").flatMap(ScreenshotScreen.init)
        #else
        nil
        #endif
    }

    /// The accounts signed in, held in memory only.
    var accounts: [Account] {
        self == .accounts ? DemoData.accounts : []
    }

    /// The app selected in the split view. Every screen shows its builds beside the list, so
    /// the detail column is never left empty.
    var app: CiApp? {
        DemoData.apps.first(where: { $0.id == "demo-app-sirius" })
    }

    func appPath(regular: Bool) -> [AppDestination] {
        guard let app, regular || self == .builds else { return [] }
        var path: [AppDestination] = [.app(app)]
        if regular && self == .builds,
           let buildRun = DemoData.buildRuns(forWorkflowID: "\(app.id)-workflow-ios")
               .first(where: { $0.attributes.completionStatus == .succeeded }) {
            path.append(.build(BuildRunRoute(app: app, buildRun: buildRun)))
        }
        return path
    }
}
