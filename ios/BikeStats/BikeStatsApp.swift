import SwiftUI

@main
struct BikeStatsApp: App {
    @State private var engine = RideEngine()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(engine)
                .preferredColorScheme(.dark)
                .tint(.yellow)
        }
    }
}
