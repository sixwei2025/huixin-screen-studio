import Foundation
import SwiftUI
import AppKit
import Combine
import AVFoundation

@MainActor
final class StudioViewModel: ObservableObject {
    enum Mode {
        case setup
        case recording
        case editor
    }

    @Published var mode: Mode = .setup
    @Published var permissions = PermissionsManager()
    @Published var cameraManager = CameraAndMicRecorder()

    @Published var captureTargets: [CaptureTarget] = []
    @Published var selectedTargetID: String = ""
    @Published var selectedCameraID: String = ""
    @Published var selectedMicID: String = ""

    @Published var enableCamera: Bool = true
    @Published var enableMic: Bool = true
    @Published var enableSystemAudio: Bool = true

    @Published var settings = StudioSettings()

    // 录制状态
    @Published var elapsedSeconds: Double = 0
    @Published var recordedClicks: Int = 0
    @Published var statusMessage: String = "准备就绪"
    @Published var errorMessage: String?

    // 后期预览与导出状态
    @Published var currentSession: RecordingSession?
    @Published var previewTime: Double = 0
    @Published var previewImage: NSImage?
    @Published var isPlayingPreview: Bool = false
    @Published var isExporting: Bool = false
    @Published var exportProgress: Double = 0
    @Published var lastExportedURL: URL?

    private let screenRecorder = ScreenRecorder()
    private let cursorTracker = CursorTracker()
    private let renderer = StudioRenderer()

    private var recordTimer: Timer?
    private var playTimer: Timer?
    private var previewAudioPlayer: AVAudioPlayer?
    private var activeSessionDir: URL?
    private var previewRenderTask: Task<Void, Never>?

    var onRecordingStateChanged: ((Bool, Double) -> Void)?

    init() {
        cursorTracker.onClickCountChanged = { [weak self] count in
            Task { @MainActor in
                self?.recordedClicks = count
            }
        }
    }

    private var hasDoneInitialScreenQuery = false

    func onAppear() {
        permissions.refresh()
        cameraManager.refreshDevices()
        Task {
            // 启动时仅主动试探一次 ScreenCaptureKit，不盲信旧版 CGPreflight 缓存
            let shouldQuery = !hasDoneInitialScreenQuery
            hasDoneInitialScreenQuery = true
            await refreshTargets(forceQuery: shouldQuery)
            applyDefaultDevices()
            updateCameraPreview()
        }
    }

    func handleAppDidBecomeActive() {
        guard mode == .setup else { return }
        permissions.refresh()
        cameraManager.refreshDevices()
        Task {
            if permissions.screenRecordingGranted {
                await refreshTargets(forceQuery: true)
            }
            applyDefaultDevices()
            updateCameraPreview()
        }
    }

    func refreshTargets(forceQuery: Bool = false) async {
        permissions.refresh()
        guard permissions.screenRecordingGranted || forceQuery else {
            self.captureTargets = []
            return
        }
        do {
            let list = try await ScreenRecorder.fetchCaptureTargets()
            self.captureTargets = list
            if !list.isEmpty {
                self.permissions.screenRecordingGranted = true
            }
            if self.selectedTargetID.isEmpty || !list.contains(where: { $0.id == self.selectedTargetID }) {
                self.selectedTargetID = list.first?.id ?? ""
            }
            self.errorMessage = nil
        } catch {
            self.captureTargets = []
            self.permissions.screenRecordingGranted = false
            self.errorMessage = "读取屏幕失败：\(error.localizedDescription)"
        }
    }

    func relaunchApp() {
        let bundlePath = Bundle.main.bundlePath
        let task = Process()
        task.launchPath = "/bin/sh"
        task.arguments = ["-c", "sleep 0.4 && open \"\(bundlePath)\""]
        try? task.run()
        NSApp.terminate(nil)
    }

    func applyDefaultDevices() {
        if selectedCameraID.isEmpty, let firstCam = cameraManager.availableCameras.first {
            selectedCameraID = firstCam.id
        }
        if selectedMicID.isEmpty, let firstMic = cameraManager.availableMicrophones.first {
            selectedMicID = firstMic.id
        }
    }

    func updateCameraPreview() {
        cameraManager.configurePreview(
            cameraID: selectedCameraID.isEmpty ? nil : selectedCameraID,
            micID: selectedMicID.isEmpty ? nil : selectedMicID,
            enableCamera: enableCamera,
            enableMic: enableMic
        )
    }

    // MARK: - 开始录制
    func startRecording() {
        permissions.refresh()
        guard let target = captureTargets.first(where: { $0.id == selectedTargetID }) ?? captureTargets.first else {
            errorMessage = "未找到可录制的屏幕或窗口，请先刷新并授予屏幕录制权限。"
            return
        }

        errorMessage = nil
        statusMessage = "正在启动录制..."

        let rootDir = Self.recordingsRootDirectory()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let sessionDir = rootDir.appendingPathComponent("Rec_\(formatter.string(from: Date()))", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        } catch {
            errorMessage = "创建录制目录失败：\(error.localizedDescription)"
            return
        }

        self.activeSessionDir = sessionDir
        let screenURL = sessionDir.appendingPathComponent("screen.mov")
        let camURL = enableCamera ? sessionDir.appendingPathComponent("camera.mov") : nil
        let micURL = enableMic ? sessionDir.appendingPathComponent("mic.m4a") : nil

        Task {
            do {
                try cameraManager.startRecording(cameraURL: camURL, micURL: micURL)
                try await screenRecorder.startRecording(
                    target: target,
                    outputURL: screenURL,
                    captureSystemAudio: enableSystemAudio,
                    fps: settings.exportFPS.rawValue
                )
                cursorTracker.start(captureFrame: screenRecorder.captureFrame)

                self.elapsedSeconds = 0
                self.recordedClicks = 0
                self.mode = .recording
                self.statusMessage = "录制中..."
                self.onRecordingStateChanged?(true, 0)

                // 录制开始后自动收起主窗口，避免挡住录制内容
                NSApp.windows.forEach { $0.miniaturize(nil) }

                self.recordTimer?.invalidate()
                self.recordTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                    Task { @MainActor in
                        guard let self = self else { return }
                        self.elapsedSeconds += 0.2
                        self.onRecordingStateChanged?(true, self.elapsedSeconds)
                    }
                }
            } catch {
                _ = await cameraManager.stopRecording()
                self.errorMessage = "启动录制失败：\(error.localizedDescription)"
                self.statusMessage = "录制启动失败"
            }
        }
    }

    // MARK: - 停止录制并进入预览调参台
    func stopRecording() {
        guard mode == .recording else { return }
        recordTimer?.invalidate()
        recordTimer = nil
        statusMessage = "正在保存录制素材..."
        onRecordingStateChanged?(false, 0)

        let samples = cursorTracker.stop()

        Task {
            let screenResult = await screenRecorder.stopRecording()
            let camResult = await cameraManager.stopRecording()

            // 恢复主窗口显示
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.forEach {
                if $0.isMiniaturized { $0.deminiaturize(nil) }
                $0.makeKeyAndOrderFront(nil)
            }

            guard let sessionDir = self.activeSessionDir else {
                self.mode = .setup
                return
            }

            let duration = max(0.5, screenResult.duration)
            let zoomSegments = ZoomPlanner.buildSegments(from: samples, totalDuration: duration)

            let screenURL = sessionDir.appendingPathComponent("screen.mov")
            let camURL = camResult.hasCamera ? sessionDir.appendingPathComponent("camera.mov") : nil
            let micURL = camResult.hasMic ? sessionDir.appendingPathComponent("mic.m4a") : nil

            let meta = RecordingMetadata(
                createdAt: Date(),
                duration: duration,
                screenWidth: screenRecorder.recordedWidth,
                screenHeight: screenRecorder.recordedHeight,
                hasCamera: camResult.hasCamera,
                hasSystemAudio: screenResult.hasSystemAudio,
                hasMicAudio: camResult.hasMic,
                captureFrame: screenRecorder.captureFrame
            )

            // 落盘轨迹与元数据，方便复盘
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            if let cursorData = try? encoder.encode(samples) {
                try? cursorData.write(to: sessionDir.appendingPathComponent("cursor.json"))
            }
            if let metaData = try? encoder.encode(meta) {
                try? metaData.write(to: sessionDir.appendingPathComponent("meta.json"))
            }

            let session = RecordingSession(
                directory: sessionDir,
                screenVideoURL: screenURL,
                cameraVideoURL: camURL,
                micAudioURL: micURL,
                cursorSamples: samples,
                zoomSegments: zoomSegments,
                metadata: meta
            )

            self.settings.showCamera = camResult.hasCamera
            self.settings.includeSystemAudio = screenResult.hasSystemAudio
            self.settings.includeMicAudio = camResult.hasMic

            self.currentSession = session
            self.previewTime = min(0.5, duration / 2.0)
            self.lastExportedURL = nil
            self.mode = .editor
            self.statusMessage = "录制完成（时长 \(Self.formatTime(duration))，检测到 \(zoomSegments.count) 处自动缩放）"
            self.requestPreviewRender()
        }
    }

    // MARK: - 实时预览渲染
    func requestPreviewRender() {
        guard let session = currentSession else { return }
        let t = previewTime
        let currentSettings = settings
        let rendererRef = renderer

        previewRenderTask?.cancel()
        previewRenderTask = Task.detached(priority: .userInitiated) {
            let img = rendererRef.renderPreviewImage(
                session: session,
                time: t,
                settings: currentSettings,
                previewSize: CGSize(width: 1120, height: 630)
            )
            if Task.isCancelled { return }
            await MainActor.run {
                if let img = img {
                    self.previewImage = img
                }
            }
        }
    }

    func togglePreviewPlayback() {
        if isPlayingPreview {
            stopPreviewPlayback()
        } else {
            guard let session = currentSession else { return }
            if previewTime >= session.metadata.duration - 0.1 {
                previewTime = 0
            }

            // 同步播放录制的麦克风人声
            if let micURL = session.micAudioURL,
               let player = try? AVAudioPlayer(contentsOf: micURL) {
                player.currentTime = min(previewTime, max(0, player.duration - 0.05))
                player.prepareToPlay()
                player.play()
                previewAudioPlayer = player
            }

            isPlayingPreview = true
            playTimer?.invalidate()
            playTimer = Timer.scheduledTimer(withTimeInterval: 0.10, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, let s = self.currentSession else { return }
                    let next: Double
                    if let player = self.previewAudioPlayer, player.isPlaying {
                        next = player.currentTime
                    } else {
                        next = self.previewTime + 0.10
                    }
                    if next >= s.metadata.duration {
                        self.previewTime = s.metadata.duration
                        self.stopPreviewPlayback()
                    } else {
                        self.previewTime = next
                        self.requestPreviewRender()
                    }
                }
            }
        }
    }

    func stopPreviewPlayback() {
        isPlayingPreview = false
        previewAudioPlayer?.stop()
        previewAudioPlayer = nil
        playTimer?.invalidate()
        playTimer = nil
    }

    func toggleZoomSegment(_ id: UUID) {
        guard var session = currentSession,
              let idx = session.zoomSegments.firstIndex(where: { $0.id == id }) else { return }
        session.zoomSegments[idx].enabled.toggle()
        currentSession = session
        requestPreviewRender()
    }

    func returnToSetup() {
        stopPreviewPlayback()
        mode = .setup
        statusMessage = "准备就绪"
        updateCameraPreview()
    }

    // MARK: - 一键硬件加速导出 MP4
    func exportCurrentSession() {
        guard let session = currentSession, !isExporting else { return }
        stopPreviewPlayback()

        let savePanel = NSSavePanel()
        savePanel.title = "导出高清 MP4"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        savePanel.nameFieldStringValue = "汇芯录屏_\(formatter.string(from: Date())).mp4"
        savePanel.allowedContentTypes = [.mpeg4Movie]
        savePanel.directoryURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first

        guard savePanel.runModal() == .OK, let outURL = savePanel.url else { return }

        isExporting = true
        exportProgress = 0
        errorMessage = nil
        statusMessage = "正在 GPU 硬件加速导出..."

        let currentSettings = settings
        let rendererRef = renderer

        Task.detached(priority: .userInitiated) {
            do {
                try await rendererRef.exportVideo(
                    session: session,
                    settings: currentSettings,
                    outputURL: outURL
                ) { progress in
                    Task { @MainActor in
                        self.exportProgress = progress
                    }
                }
                await MainActor.run {
                    self.isExporting = false
                    self.lastExportedURL = outURL
                    self.statusMessage = "导出成功！已保存至 \(outURL.lastPathComponent)"
                    NSWorkspace.shared.activateFileViewerSelecting([outURL])
                }
            } catch {
                await MainActor.run {
                    self.isExporting = false
                    self.errorMessage = "导出失败：\(error.localizedDescription)"
                    self.statusMessage = "导出失败"
                }
            }
        }
    }

    static func recordingsRootDirectory() -> URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return movies.appendingPathComponent("HuixinScreenStudio", isDirectory: true)
    }

    static func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }
}
