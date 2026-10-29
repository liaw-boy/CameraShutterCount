import SwiftUI

@main
public struct CameraShutterApp: App {
    public init() {}
    
    public var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 860, height: 860)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("檢查更新…") { Updater.shared.checkForUpdates() }
                    .disabled(!Updater.shared.canCheck)
            }
        }
    }
}
