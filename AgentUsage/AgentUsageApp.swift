import SwiftUI

@main
struct AgentUsageApp: App {
    @State private var selection = DashboardSelection()

    var body: some Scene {
        MenuBarExtra("Agent Usage", systemImage: "face.smiling") {
            Text("Agent Usage · \(self.selection.period.rawValue)")
            Button("Use all time") {
                self.selection.select(.allTime)
            }
            .padding()
        }
        .menuBarExtraStyle(.window)
    }
}
