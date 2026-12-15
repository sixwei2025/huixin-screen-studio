import Foundation
import AVFoundation
import CoreMedia
import AppKit

/// 管理摄像头预览、摄像头独立高清录像与麦克风独立录音（音视频会话物理隔离，杜绝静音）
final class CameraAndMicRecorder: NSObject, ObservableObject {
    let previewSession = AVCaptureSession()
    private let audioSession = AVCaptureSession()

    @Published var availableCameras: [DeviceOption] = []
    @Published var availableMicrophones: [DeviceOption] = []
    @Published var isPreviewRunning: Bool = false
    @Published var micLevel: Float = 0.0   // 0.0 ~ 1.0 实时麦克风音量电平

    private let sessionQueue = DispatchQueue(label: "com.huixin.screencraft.camera.session")
    private let audioSessionQueue = DispatchQueue(label: "com.huixin.screencraft.audio.session")
    private let videoWriterQueue = DispatchQueue(label: "com.huixin.screencraft.video.writer")
    private let audioWriterQueue = DispatchQueue(label: "com.huixin.screencraft.audio.writer")

    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()

    // 摄像头写入器
    private var videoWriter: AVAssetWriter?
    private var videoWriterInput: AVAssetWriterInput?
    private var videoSessionStarted = false

    // 麦克风写入器
    private var audioWriter: AVAssetWriter?
    private var audioWriterInput: AVAssetWriterInput?
    private var audioSessionStarted = false

    private var isRecordingVideo = false
    private var isRecordingAudio = false

    override init() {
        super.init()
        refreshDevices()
    }

    func refreshDevices() {
        let videoTypes: [AVCaptureDevice.DeviceType]
        if #available(macOS 14.0, *) {
            videoTypes = [.builtInWideAngleCamera, .continuityCamera, .external]
        } else {
            videoTypes = [.builtInWideAngleCamera, .externalUnknown]
        }

        let camDiscovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: videoTypes,
            mediaType: .video,
            position: .unspecified
        )
        let cams = camDiscovery.devices.map { DeviceOption(id: $0.uniqueID, name: $0.localizedName) }

        let micDiscovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )
        let defaultMicID = AVCaptureDevice.default(for: .audio)?.uniqueID
        let virtualKeywords = ["wemeet", "zoom", "teams", "blackhole", "virtual", "loopback", "soundflower", "obs", "vb-cable"]
        let sortedMics = micDiscovery.devices.sorted { a, b in
            let aName = a.localizedName.lowercased()
            let bName = b.localizedName.lowercased()
            let aIsVirtual = virtualKeywords.contains { aName.contains($0) }
            let bIsVirtual = virtualKeywords.contains { bName.contains($0) }
            if aIsVirtual != bIsVirtual { return !aIsVirtual }
            if a.uniqueID == defaultMicID { return true }
            if b.uniqueID == defaultMicID { return false }
            return a.localizedName < b.localizedName
        }
        let mics = sortedMics.map { DeviceOption(id: $0.uniqueID, name: $0.localizedName) }

        DispatchQueue.main.async {
            self.availableCameras = cams
            self.availableMicrophones = mics
        }
    }

    func configurePreview(cameraID: String?, micID: String?, enableCamera: Bool, enableMic: Bool) {
        // 1. 独立配置摄像头会话
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.previewSession.beginConfiguration()
            self.previewSession.sessionPreset = .hd1920x1080

            if let oldVideo = self.videoInput {
                self.previewSession.removeInput(oldVideo)
                self.videoInput = nil
            }

            if enableCamera,
               AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
               let device = self.findDevice(id: cameraID, mediaType: .video) {
                if let input = try? AVCaptureDeviceInput(device: device),
                   self.previewSession.canAddInput(input) {
                    self.previewSession.addInput(input)
                    self.videoInput = input
                }
            }

            if !self.previewSession.outputs.contains(self.videoOutput) {
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ]
                self.videoOutput.setSampleBufferDelegate(self, queue: self.videoWriterQueue)
                if self.previewSession.canAddOutput(self.videoOutput) {
                    self.previewSession.addOutput(self.videoOutput)
                }
            }

            self.previewSession.commitConfiguration()

            if self.videoInput != nil && !self.previewSession.isRunning {
                self.previewSession.startRunning()
            } else if self.videoInput == nil && self.previewSession.isRunning {
                self.previewSession.stopRunning()
            }

            DispatchQueue.main.async {
                self.isPreviewRunning = self.previewSession.isRunning && self.videoInput != nil
            }
        }

        // 2. 独立配置麦克风音频会话（与摄像头完全隔离，强制标准 48kHz 16-bit PCM）
        audioSessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.audioSession.beginConfiguration()

            if let oldAudio = self.audioInput {
                self.audioSession.removeInput(oldAudio)
                self.audioInput = nil
            }

            if enableMic,
               AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
               let mic = self.findDevice(id: micID, mediaType: .audio) {
                if let input = try? AVCaptureDeviceInput(device: mic),
                   self.audioSession.canAddInput(input) {
                    self.audioSession.addInput(input)
                    self.audioInput = input
                }
            }

            // 显式指定标准 LinearPCM，解决不同麦克风采样率/声道不兼容导致静音的问题
            self.audioOutput.audioSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            if !self.audioSession.outputs.contains(self.audioOutput) {
                self.audioOutput.setSampleBufferDelegate(self, queue: self.audioWriterQueue)
                if self.audioSession.canAddOutput(self.audioOutput) {
                    self.audioSession.addOutput(self.audioOutput)
                }
            }

            self.audioSession.commitConfiguration()

            if self.audioInput != nil && !self.audioSession.isRunning {
                self.audioSession.startRunning()
            } else if self.audioInput == nil && self.audioSession.isRunning {
                self.audioSession.stopRunning()
                DispatchQueue.main.async { self.micLevel = 0 }
            }
        }
    }

    func stopPreview() {
        sessionQueue.async { [weak self] in
            if self?.previewSession.isRunning == true {
                self?.previewSession.stopRunning()
            }
            DispatchQueue.main.async { self?.isPreviewRunning = false }
        }
        audioSessionQueue.async { [weak self] in
            if self?.audioSession.isRunning == true {
                self?.audioSession.stopRunning()
            }
            DispatchQueue.main.async { self?.micLevel = 0 }
        }
    }

    func startRecording(cameraURL: URL?, micURL: URL?) throws {
        var setupError: Error?

        videoWriterQueue.sync {
            if let camURL = cameraURL, self.videoInput != nil {
                do {
                    try? FileManager.default.removeItem(at: camURL)
                    let writer = try AVAssetWriter(outputURL: camURL, fileType: .mov)
                    let settings: [String: Any] = [
                        AVVideoCodecKey: AVVideoCodecType.h264,
                        AVVideoWidthKey: 1280,
                        AVVideoHeightKey: 720,
                        AVVideoCompressionPropertiesKey: [
                            AVVideoAverageBitRateKey: 8_000_000,
                            AVVideoExpectedSourceFrameRateKey: 30
                        ]
                    ]
                    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
                    input.expectsMediaDataInRealTime = true
                    if writer.canAdd(input) { writer.add(input) }
                    writer.startWriting()
                    self.videoWriter = writer
                    self.videoWriterInput = input
                    self.videoSessionStarted = false
                    self.isRecordingVideo = true
                } catch {
                    setupError = error
                }
            }
        }

        if let err = setupError { throw err }

        audioWriterQueue.sync {
            if let mURL = micURL, self.audioInput != nil {
                do {
                    try? FileManager.default.removeItem(at: mURL)
                    let writer = try AVAssetWriter(outputURL: mURL, fileType: .m4a)
                    let settings: [String: Any] = [
                        AVFormatIDKey: kAudioFormatMPEG4AAC,
                        AVSampleRateKey: 48_000,
                        AVNumberOfChannelsKey: 1,
                        AVEncoderBitRateKey: 192_000
                    ]
                    let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
                    input.expectsMediaDataInRealTime = true
                    if writer.canAdd(input) { writer.add(input) }
                    writer.startWriting()
                    self.audioWriter = writer
                    self.audioWriterInput = input
                    self.audioSessionStarted = false
                    self.isRecordingAudio = true
                } catch {
                    setupError = error
                }
            }
        }

        if let err = setupError { throw err }
    }

    func stopRecording() async -> (hasCamera: Bool, hasMic: Bool) {
        let camOK: Bool = await withCheckedContinuation { continuation in
            videoWriterQueue.async {
                self.isRecordingVideo = false
                if let vw = self.videoWriter, self.videoSessionStarted {
                    self.videoWriterInput?.markAsFinished()
                    vw.finishWriting {
                        continuation.resume(returning: true)
                    }
                } else {
                    self.videoWriter?.cancelWriting()
                    continuation.resume(returning: false)
                }
                self.videoWriter = nil
                self.videoWriterInput = nil
                self.videoSessionStarted = false
            }
        }

        let micOK: Bool = await withCheckedContinuation { continuation in
            audioWriterQueue.async {
                self.isRecordingAudio = false
                if let aw = self.audioWriter, self.audioSessionStarted {
                    self.audioWriterInput?.markAsFinished()
                    aw.finishWriting {
                        continuation.resume(returning: true)
                    }
                } else {
                    self.audioWriter?.cancelWriting()
                    continuation.resume(returning: false)
                }
                self.audioWriter = nil
                self.audioWriterInput = nil
                self.audioSessionStarted = false
            }
        }

        return (camOK, micOK)
    }

    private func findDevice(id: String?, mediaType: AVMediaType) -> AVCaptureDevice? {
        if let id = id, let matched = AVCaptureDevice(uniqueID: id) {
            return matched
        }
        return AVCaptureDevice.default(for: mediaType)
    }
}

extension CameraAndMicRecorder: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        if output == videoOutput {
            if isRecordingVideo, let writer = videoWriter, let input = videoWriterInput {
                if !videoSessionStarted {
                    writer.startSession(atSourceTime: pts)
                    videoSessionStarted = true
                }
                if input.isReadyForMoreMediaData && writer.status == .writing {
                    input.append(sampleBuffer)
                }
            }
        } else if output == audioOutput {
            let level = Self.computeAudioLevel(sampleBuffer: sampleBuffer)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.micLevel = self.micLevel * 0.4 + level * 0.6
            }

            if isRecordingAudio, let writer = audioWriter, let input = audioWriterInput {
                if !audioSessionStarted {
                    writer.startSession(atSourceTime: pts)
                    audioSessionStarted = true
                }
                if input.isReadyForMoreMediaData && writer.status == .writing {
                    input.append(sampleBuffer)
                }
            }
        }
    }

    private static func computeAudioLevel(sampleBuffer: CMSampleBuffer) -> Float {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return 0 }
        var length = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer) == kCMBlockBufferNoErr,
              let ptr = dataPointer, length >= 2 else { return 0 }

        let count = min(length / MemoryLayout<Int16>.size, 512)
        let samples = ptr.withMemoryRebound(to: Int16.self, capacity: count) { $0 }
        var peak: Float = 0
        for i in 0..<count {
            let v = abs(Float(samples[i])) / 32768.0
            if v > peak { peak = v }
        }
        return min(1.0, pow(peak, 0.5) * 1.45)
    }
}
