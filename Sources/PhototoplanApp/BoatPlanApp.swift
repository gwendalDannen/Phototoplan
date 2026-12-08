import SwiftUI

@main
struct PhototoplanApplication: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 1100, minHeight: 700)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1240, height: 800)
    }
}
