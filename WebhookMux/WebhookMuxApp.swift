import SwiftUI

@main
struct WebhookMuxApp: App {
    init() {
        // Headless launchd mode: run the listener and never construct a scene.
        if CommandLine.arguments.contains("--listen") {
            let finished = DispatchSemaphore(value: 0)
            Task.detached {
                await ListenerMain.run(arguments: CommandLine.arguments)
                finished.signal()
            }
            finished.wait()
            exit(0)
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
