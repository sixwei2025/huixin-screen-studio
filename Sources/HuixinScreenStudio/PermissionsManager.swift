import Foundation
import AVFoundation
import CoreGraphics
import AppKit

@MainActor
final class PermissionsManager: ObservableObject {
    @Published var screenRecordingGranted: Bool = false
    @Published var cameraGranted: Bool = false
    @Published var microphoneGranted: Bool = false

    init() {
        refresh()
    }

    func refresh() {
        screenRecordingGranted = CGPreflightScreenCaptureAccess()
        cameraGranted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        microphoneGranted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    func requestScreenRecording() {
        // 仅打开系统设置页，不反复调用 CGRequestScreenCaptureAccess 避免骚扰弹窗
        openSystemSettings(anchor: "Privacy_ScreenCapture")
    }

    func requestCamera() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            Task { @MainActor in
                self?.cameraGranted = granted
                if !granted {
                    self?.openSystemSettings(anchor: "Privacy_Camera")
                }
            }
        }
    }

    func requestMicrophone() {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            Task { @MainActor in
                self?.microphoneGranted = granted
                if !granted {
                    self?.openSystemSettings(anchor: "Privacy_Microphone")
                }
            }
        }
    }

    func openSystemSettings(anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
