import SwiftUI

@main
struct AIMonitorApp: App {
    @State private var store: MonitorStore

    init() {
        let store = MonitorStore()
        _store = State(initialValue: store)
        Dump.runIfRequested(store)
    }

    var body: some Scene {
        MenuBarExtra {
            MonitorPanel(store: store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}
