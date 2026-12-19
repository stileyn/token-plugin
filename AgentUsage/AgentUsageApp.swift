import SwiftUI

@main
struct AgentUsageApp: App {
    var body: some Scene {
        MenuBarExtra("Agent Usage", systemImage: "face.smiling") {
            Text("Agent Usage")
                .padding()
        }
        .menuBarExtraStyle(.window)
    }
}
