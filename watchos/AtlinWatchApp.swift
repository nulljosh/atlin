import SwiftUI

@main
struct AtlinWatchApp: App {
    var body: some Scene {
        WindowGroup {
            GlanceView(title: "Saved homes", empty: "Save a home in Atlin on your iPhone to see it here.", tint: .green)
        }
    }
}
