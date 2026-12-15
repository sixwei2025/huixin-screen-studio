import SwiftUI
import AppKit

@main
struct HuixinScreenStudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var viewModel = StudioViewModel()

    var body: some Scene {
        WindowGroup("汇芯录屏") {
            ContentView(vm: viewModel)
                .frame(minWidth: 980, minHeight: 650)
                .onAppear {
                    appDelegate.bind(viewModel: viewModel)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 720)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private weak var viewModel: StudioViewModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            for window in NSApp.windows {
                window.titlebarAppearsTransparent = true
                window.isMovableByWindowBackground = true
                window.backgroundColor = NSColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1.0)
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        viewModel?.handleAppDidBecomeActive()
    }

    func bind(viewModel: StudioViewModel) {
        self.viewModel = viewModel
        viewModel.onRecordingStateChanged = { [weak self] isRecording, elapsed in
            self?.updateStatusBar(isRecording: isRecording, elapsed: elapsed)
        }
    }

    private func updateStatusBar(isRecording: Bool, elapsed: Double) {
        if isRecording {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.button?.target = self
                item.button?.action = #selector(stopFromStatusBar)
                statusItem = item
            }
            statusItem?.button?.title = "🔴 \(StudioViewModel.formatTime(elapsed)) 停止"
        } else {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    @objc private func stopFromStatusBar() {
        viewModel?.stopRecording()
    }
}
