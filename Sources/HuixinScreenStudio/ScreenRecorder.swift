import Foundation
import ScreenCaptureKit
import AVFoundation
import CoreMedia
import AppKit

/// 基于 macOS ScreenCaptureKit 的 60fps 高清录屏 + 系统音频内录引擎
final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?

    private let videoQueue = DispatchQueue(label: "com.huixin.screenstudio.screen.video")
    private let audioQueue = DispatchQueue(label: "com.huixin.screenstudio.screen.audio")
    private let writerLock = NSLock()

    private var sessionStarted = false
    private var firstPTS: CMTime = .invalid
    private var lastPTS: CMTime = .invalid
    private var isRecording = false
    private var wroteSystemAudio = false

    private(set) var recordedWidth: Int = 1920
    private(set) var recordedHeight: Int = 1080
    private(set) var captureFrame: CGRect = .zero

    /// 列举所有可录制的显示器与窗口
    static func fetchCaptureTargets() async throws -> [CaptureTarget] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var targets: [CaptureTarget] = []

        for (index, display) in content.displays.enumerated() {
            let name = index == 0 ? "主显示器 (\(Int(display.width))×\(Int(display.height)))"
                                  : "显示器 \(index + 1) (\(Int(display.width))×\(Int(display.height)))"
            targets.append(
                CaptureTarget(
                    id: "display-\(display.displayID)",
                    title: name,
                    subtitle: "全屏录制",
                    kind: .display(display.displayID),
                    frame: display.frame
                )
            )
        }

        let currentPID = ProcessInfo.processInfo.processIdentifier
        for window in content.windows {
            guard let app = window.owningApplication,
                  app.processID != currentPID,
                  window.isOnScreen,
                  window.frame.width >= 300,
                  window.frame.height >= 200,
                  let title = window.title,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            targets.append(
                CaptureTarget(
                    id: "window-\(window.windowID)",
                    title: "\(app.applicationName) — \(title)",
                    subtitle: "窗口 (\(Int(window.frame.width))×\(Int(window.frame.height)))",
                    kind: .window(window.windowID),
                    frame: window.frame
                )
            )
        }

        return targets
    }

    func startRecording(target: CaptureTarget, outputURL: URL, captureSystemAudio: Bool, fps: Int = 60) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)

        let filter: SCContentFilter
        let targetRect: CGRect
        let scaleFactor: CGFloat

        switch target.kind {
        case .display(let displayID):
            guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
                throw NSError(domain: "ScreenRecorder", code: -1, userInfo: [NSLocalizedDescriptionKey: "未找到可用显示器"])
            }
            // 排除本应用窗口，防止录屏控制条入画
            let excludedApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            filter = SCContentFilter(display: display, excludingApplications: excludedApps, exceptingWindows: [])
            targetRect = display.frame
            scaleFactor = NSScreen.screens.first(where: {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display.displayID
            })?.backingScaleFactor ?? 2.0

        case .window(let windowID):
            guard let window = content.windows.first(where: { $0.windowID == windowID }) else {
                throw NSError(domain: "ScreenRecorder", code: -2, userInfo: [NSLocalizedDescriptionKey: "目标窗口已关闭或不可见"])
            }
            filter = SCContentFilter(desktopIndependentWindow: window)
            targetRect = window.frame
            scaleFactor = NSScreen.main?.backingScaleFactor ?? 2.0
        }

        self.captureFrame = targetRect

        // 计算偶数像素的高清分辨率（上限 3840 宽）
        var pixelW = Int(targetRect.width * scaleFactor)
        var pixelH = Int(targetRect.height * scaleFactor)
        if pixelW > 3840 {
            let ratio = 3840.0 / Double(pixelW)
            pixelW = 3840
            pixelH = Int(Double(pixelH) * ratio)
        }
        pixelW = max(640, pixelW - (pixelW % 2))
        pixelH = max(360, pixelH - (pixelH % 2))
        self.recordedWidth = pixelW
        self.recordedHeight = pixelH

        try? FileManager.default.removeItem(at: outputURL)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: pixelW,
            AVVideoHeightKey: pixelH,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: pixelW >= 2560 ? 28_000_000 : 18_000_000,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]
        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vInput.expectsMediaDataInRealTime = true
        if writer.canAdd(vInput) {
            writer.add(vInput)
        }

        var aInput: AVAssetWriterInput?
        if captureSystemAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000
            ]
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = true
            if writer.canAdd(input) {
                writer.add(input)
                aInput = input
            }
        }

        writer.startWriting()

        writerLock.withLock {
            self.assetWriter = writer
            self.videoInput = vInput
            self.audioInput = aInput
            self.sessionStarted = false
            self.firstPTS = .invalid
            self.lastPTS = .invalid
            self.wroteSystemAudio = false
            self.isRecording = true
        }

        let config = SCStreamConfiguration()
        config.width = pixelW
        config.height = pixelH
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = true
        config.queueDepth = 6
        config.capturesAudio = captureSystemAudio
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2

        let scStream = SCStream(filter: filter, configuration: config, delegate: self)
        try scStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: videoQueue)
        if captureSystemAudio {
            try scStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        }

        self.stream = scStream
        try await scStream.startCapture()
    }

    func stopRecording() async -> (duration: Double, hasSystemAudio: Bool) {
        writerLock.withLock {
            isRecording = false
        }

        if let scStream = stream {
            try? await scStream.stopCapture()
            stream = nil
        }

        return await withCheckedContinuation { continuation in
            writerLock.lock()
            let writer = self.assetWriter
            let vInput = self.videoInput
            let aInput = self.audioInput
            let started = self.sessionStarted
            let duration: Double
            if self.firstPTS.isValid && self.lastPTS.isValid {
                duration = max(0.1, CMTimeGetSeconds(CMTimeSubtract(self.lastPTS, self.firstPTS)))
            } else {
                duration = 0.0
            }
            let hasSysAudio = self.wroteSystemAudio
            self.assetWriter = nil
            self.videoInput = nil
            self.audioInput = nil
            self.sessionStarted = false
            writerLock.unlock()

            guard let writer = writer, started else {
                writer?.cancelWriting()
                continuation.resume(returning: (duration, false))
                return
            }

            vInput?.markAsFinished()
            aInput?.markAsFinished()
            writer.finishWriting {
                continuation.resume(returning: (duration, hasSysAudio))
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }

        writerLock.lock()
        defer { writerLock.unlock() }

        guard isRecording, let writer = assetWriter, writer.status == .writing else { return }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard pts.isValid else { return }

        switch type {
        case .screen:
            // 仅写入有效新帧（过滤 ScreenCaptureKit 空闲心跳帧）
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let statusRaw = attachments.first?[.status] as? Int,
                  let status = SCFrameStatus(rawValue: statusRaw),
                  status == .complete else {
                return
            }

            if !sessionStarted {
                writer.startSession(atSourceTime: pts)
                firstPTS = pts
                sessionStarted = true
            }
            lastPTS = pts
            if let vInput = videoInput, vInput.isReadyForMoreMediaData {
                vInput.append(sampleBuffer)
            }

        case .audio:
            guard sessionStarted else { return }
            if let aInput = audioInput, aInput.isReadyForMoreMediaData {
                aInput.append(sampleBuffer)
                wroteSystemAudio = true
            }

        default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("[ScreenRecorder] stream stopped with error: \(error.localizedDescription)")
    }
}
