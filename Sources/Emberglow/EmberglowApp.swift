import AppKit
import SwiftUI

@main
enum Entry {
    @MainActor
    static func main() {
        // Developer checks that run without the menu bar app. See Diagnostics.swift.
        if let status = Diagnostics.run(arguments: Array(CommandLine.arguments.dropFirst())) {
            exit(status)
        }
        EmberglowApp.main()
    }
}

struct EmberglowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            PanelView()
                .environmentObject(model)
        } label: {
            Image(systemName: model.isFiltering ? "sun.horizon.fill" : "sun.horizon")
                .accessibilityLabel("Emberglow")
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Two copies would fight over the same gamma tables.
        if let id = Bundle.main.bundleIdentifier,
            NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1
        {
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.accessory)
        AppModel.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.shutdown()
    }
}
