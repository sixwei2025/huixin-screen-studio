import Foundation
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Metal
import AppKit

/// 核心 GPU 画面合成器（预览与 60fps 硬件加速导出共用同一套渲染管线）
final class StudioRenderer {
    let ciContext: CIContext

    init() {
        if let device = MTLCreateSystemDefaultDevice() {
            self.ciContext = CIContext(mtlDevice: device, options: [.workingColorSpace: CGColorSpaceCreateDeviceRGB()])
        } else {
            self.ciContext = CIContext(options: [.useSoftwareRenderer: false])
        }
    }

    // MARK: - 单帧 GPU 合成（背景 + 缩放圆角屏幕 + 点击波纹 + 圆形/圆角露脸）
    func composeFrame(
        screenImage: CIImage,
        cameraImage: CIImage?,
        time: Double,
        outputSize: CGSize,
        settings: StudioSettings,
        zoomSegments: [ZoomSegment],
        cursorSamples: [CursorSample]
    ) -> CIImage {
        let outW = outputSize.width
        let outH = outputSize.height
        let outRect = CGRect(x: 0, y: 0, width: outW, height: outH)

        // 1. 渐变背景
        var canvas = makeGradientBackground(preset: settings.background, size: outputSize)

        // 2. 自动缩放裁切屏幕帧
        let zoomState = ZoomPlanner.state(
            at: time,
            segments: zoomSegments,
            targetScale: settings.zoomScale,
            enabled: settings.autoZoomEnabled
        )

        let srcExtent = screenImage.extent
        let cropW = srcExtent.width / zoomState.scale
        let cropH = srcExtent.height / zoomState.scale
        var cropX = srcExtent.minX + zoomState.focusX * srcExtent.width - cropW / 2.0
        var cropY = srcExtent.minY + zoomState.focusY * srcExtent.height - cropH / 2.0
        cropX = max(srcExtent.minX, min(srcExtent.maxX - cropW, cropX))
        cropY = max(srcExtent.minY, min(srcExtent.maxY - cropH, cropY))
        let cropRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)

        var processedScreen = screenImage
            .cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))

        // 叠加精致点击波纹（在屏幕画面坐标系内）
        if settings.showClickRipple,
           let ripple = ZoomPlanner.activeClickRipple(at: time, samples: cursorSamples) {
            let rx = (ripple.x * srcExtent.width) - (cropRect.minX - srcExtent.minX)
            let ry = (ripple.y * srcExtent.height) - (cropRect.minY - srcExtent.minY)
            if rx >= 0 && rx <= cropW && ry >= 0 && ry <= cropH {
                if let rippleImg = makeClickRipple(
                    center: CGPoint(x: rx, y: ry),
                    progress: ripple.progress,
                    baseRadius: max(22.0, cropH * 0.032)
                ) {
                    processedScreen = rippleImg.composited(over: processedScreen)
                        .cropped(to: CGRect(x: 0, y: 0, width: cropW, height: cropH))
                }
            }
        }

        // 计算带边距的居中摆放区域（保持屏幕原始宽高比）
        let padX = outW * settings.paddingRatio
        let padY = outH * settings.paddingRatio
        let availW = max(100, outW - padX * 2.0)
        let availH = max(100, outH - padY * 2.0)

        let fitScale = min(availW / cropW, availH / cropH)
        let dispW = cropW * fitScale
        let dispH = cropH * fitScale
        let dispX = (outW - dispW) / 2.0
        let dispY = (outH - dispH) / 2.0
        let dispRect = CGRect(x: dispX, y: dispY, width: dispW, height: dispH)

        let scaledScreen = processedScreen
            .transformed(by: CGAffineTransform(scaleX: fitScale, y: fitScale))
            .transformed(by: CGAffineTransform(translationX: dispX, y: dispY))

        let scaledRadius = CGFloat(settings.cornerRadius) * (outH / 1080.0)

        // 圆角遮罩 + 柔和投影
        let screenMask = makeRoundedMask(rect: dispRect, radius: scaledRadius)
        if settings.shadowOpacity > 0.01 {
            let shadow = makeDropShadow(mask: screenMask, opacity: settings.shadowOpacity, blurRadius: 28.0 * (outH / 1080.0), offsetY: -12.0 * (outH / 1080.0))
            canvas = shadow.composited(over: canvas)
        }

        let maskedScreen = applyMask(image: scaledScreen, mask: screenMask)
        canvas = maskedScreen.composited(over: canvas)

        // 3. 露脸摄像头画中画
        if settings.showCamera, let camRaw = cameraImage {
            let camLayer = composeCameraOverlay(
                cameraImage: camRaw,
                outputSize: outputSize,
                settings: settings
            )
            canvas = camLayer.composited(over: canvas)
        }

        return canvas.cropped(to: outRect)
    }

    // MARK: - 实时预览渲染为 NSImage
    func renderPreviewImage(
        session: RecordingSession,
        time: Double,
        settings: StudioSettings,
        previewSize: CGSize = CGSize(width: 1280, height: 720)
    ) -> NSImage? {
        let cmTime = CMTime(seconds: time, preferredTimescale: 600)
        guard let screenCG = extractCGImage(from: session.screenVideoURL, at: cmTime) else {
            return nil
        }
        let screenCI = CIImage(cgImage: screenCG)

        var camCI: CIImage?
        if settings.showCamera, let camURL = session.cameraVideoURL,
           let camCG = extractCGImage(from: camURL, at: cmTime) {
            camCI = CIImage(cgImage: camCG)
        }

        let composed = composeFrame(
            screenImage: screenCI,
            cameraImage: camCI,
            time: time,
            outputSize: previewSize,
            settings: settings,
            zoomSegments: session.zoomSegments,
            cursorSamples: session.cursorSamples
        )

        guard let outCG = ciContext.createCGImage(composed, from: CGRect(origin: .zero, size: previewSize)) else {
            return nil
        }
        return NSImage(cgImage: outCG, size: previewSize)
    }

    private func extractCGImage(from url: URL, at time: CMTime) -> CGImage? {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)
        return try? gen.copyCGImage(at: time, actualTime: nil)
    }

    // MARK: - 硬件加速高清 MP4 导出（含系统音频 + 麦克风混音）
    func exportVideo(
        session: RecordingSession,
        settings: StudioSettings,
        outputURL: URL,
        progressHandler: @escaping (Double) -> Void
    ) async throws {
        try? FileManager.default.removeItem(at: outputURL)

        let screenAsset = AVURLAsset(url: session.screenVideoURL)
        guard let screenTrack = try await screenAsset.loadTracks(withMediaType: .video).first else {
            throw NSError(domain: "StudioRenderer", code: -10, userInfo: [NSLocalizedDescriptionKey: "无法读取录屏视频轨道"])
        }

        let duration = try await screenAsset.load(.duration)
        let totalSeconds = max(0.1, CMTimeGetSeconds(duration))
        let fps = settings.exportFPS.rawValue
        let totalFrames = max(1, Int(ceil(totalSeconds * Double(fps))))
        let outSize = settings.exportResolution.size

        // 先导出纯视频到临时文件，再与音轨快速无损封装为最终 MP4
        let tempVideoURL = outputURL.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString)_video.mp4")
        try? FileManager.default.removeItem(at: tempVideoURL)

        // Screen Reader
        let screenReader = try AVAssetReader(asset: screenAsset)
        let readerSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let screenOutput = AVAssetReaderTrackOutput(track: screenTrack, outputSettings: readerSettings)
        screenOutput.alwaysCopiesSampleData = false
        screenReader.add(screenOutput)
        screenReader.startReading()

        // Camera Reader (可选)
        var camReader: AVAssetReader?
        var camOutput: AVAssetReaderTrackOutput?
        if settings.showCamera, let camURL = session.cameraVideoURL {
            let camAsset = AVURLAsset(url: camURL)
            if let camTrack = try? await camAsset.loadTracks(withMediaType: .video).first {
                let reader = try AVAssetReader(asset: camAsset)
                let output = AVAssetReaderTrackOutput(track: camTrack, outputSettings: readerSettings)
                output.alwaysCopiesSampleData = false
                reader.add(output)
                reader.startReading()
                camReader = reader
                camOutput = output
            }
        }

        // Video Writer (Apple Hardware H.264)
        let writer = try AVAssetWriter(outputURL: tempVideoURL, fileType: .mp4)
        let writerSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(outSize.width),
            AVVideoHeightKey: Int(outSize.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: settings.exportResolution.bitrate,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: writerSettings)
        writerInput.expectsMediaDataInRealTime = false

        let pixelBufferAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(outSize.width),
            kCVPixelBufferHeightKey as String: Int(outSize.height),
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: pixelBufferAttrs
        )

        writer.add(writerInput)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        // 维护当前最新一帧（按时间推进，避免丢帧或帧率不一致导致花屏）
        var currentScreenSample: (time: Double, image: CIImage)?
        var nextScreenSample: (time: Double, image: CIImage)?
        var screenFirstTime: Double?

        func pullNextScreen() -> (time: Double, image: CIImage)? {
            guard let sb = screenOutput.copyNextSampleBuffer(),
                  let pb = CMSampleBufferGetImageBuffer(sb) else { return nil }
            let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
            if screenFirstTime == nil { screenFirstTime = pts }
            let rel = max(0.0, pts - (screenFirstTime ?? 0.0))
            return (rel, CIImage(cvPixelBuffer: pb))
        }

        var currentCamSample: (time: Double, image: CIImage)?
        var nextCamSample: (time: Double, image: CIImage)?
        var camFirstTime: Double?

        func pullNextCam() -> (time: Double, image: CIImage)? {
            guard let out = camOutput,
                  let sb = out.copyNextSampleBuffer(),
                  let pb = CMSampleBufferGetImageBuffer(sb) else { return nil }
            let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
            if camFirstTime == nil { camFirstTime = pts }
            let rel = max(0.0, pts - (camFirstTime ?? 0.0))
            return (rel, CIImage(cvPixelBuffer: pb))
        }

        currentScreenSample = pullNextScreen()
        nextScreenSample = pullNextScreen()
        currentCamSample = pullNextCam()
        nextCamSample = pullNextCam()

        guard currentScreenSample != nil else {
            throw NSError(domain: "StudioRenderer", code: -11, userInfo: [NSLocalizedDescriptionKey: "录屏视频内容为空"])
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()

        for frameIndex in 0..<totalFrames {
            let t = Double(frameIndex) / Double(fps)

            // 推进 screen 帧
            while let nxt = nextScreenSample, nxt.time <= t {
                currentScreenSample = nxt
                nextScreenSample = pullNextScreen()
            }
            // 推进 camera 帧
            while let nxt = nextCamSample, nxt.time <= t {
                currentCamSample = nxt
                nextCamSample = pullNextCam()
            }

            guard let screenCI = currentScreenSample?.image else { break }

            while !writerInput.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 2_000_000)
            }

            autoreleasepool {
                var pixelBuffer: CVPixelBuffer?
                guard let pool = adaptor.pixelBufferPool,
                      CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess,
                      let pb = pixelBuffer else {
                    return
                }

                let composed = composeFrame(
                    screenImage: screenCI,
                    cameraImage: currentCamSample?.image,
                    time: t,
                    outputSize: outSize,
                    settings: settings,
                    zoomSegments: session.zoomSegments,
                    cursorSamples: session.cursorSamples
                )

                ciContext.render(
                    composed,
                    to: pb,
                    bounds: CGRect(origin: .zero, size: outSize),
                    colorSpace: colorSpace
                )

                let pts = CMTime(value: CMTimeValue(frameIndex), timescale: CMTimeScale(fps))
                adaptor.append(pb, withPresentationTime: pts)
            }

            if frameIndex % 6 == 0 || frameIndex == totalFrames - 1 {
                let p = Double(frameIndex + 1) / Double(totalFrames) * 0.90
                await MainActor.run { progressHandler(p) }
            }
        }

        writerInput.markAsFinished()
        await withCheckedContinuation { cont in
            writer.finishWriting { cont.resume() }
        }
        screenReader.cancelReading()
        camReader?.cancelReading()

        // 混入系统内录音频与麦克风音频
        try await muxAudioTracks(
            renderedVideoURL: tempVideoURL,
            screenSourceURL: session.screenVideoURL,
            micSourceURL: session.micAudioURL,
            settings: settings,
            finalOutputURL: outputURL
        )

        try? FileManager.default.removeItem(at: tempVideoURL)
        await MainActor.run { progressHandler(1.0) }
    }

    private func muxAudioTracks(
        renderedVideoURL: URL,
        screenSourceURL: URL,
        micSourceURL: URL?,
        settings: StudioSettings,
        finalOutputURL: URL
    ) async throws {
        let composition = AVMutableComposition()

        let videoAsset = AVURLAsset(url: renderedVideoURL)
        guard let vTrack = try await videoAsset.loadTracks(withMediaType: .video).first else {
            throw NSError(domain: "StudioRenderer", code: -12, userInfo: [NSLocalizedDescriptionKey: "合成视频轨道丢失"])
        }
        let videoDuration = try await videoAsset.load(.duration)

        if let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try compVideo.insertTimeRange(CMTimeRange(start: .zero, duration: videoDuration), of: vTrack, at: .zero)
        }

        var hasAnyAudio = false

        // 系统音频轨
        if settings.includeSystemAudio {
            let srcAsset = AVURLAsset(url: screenSourceURL)
            if let sysAudio = try? await srcAsset.loadTracks(withMediaType: .audio).first {
                let sysDur = (try? await srcAsset.load(.duration)) ?? videoDuration
                let useDur = CMTimeMinimum(sysDur, videoDuration)
                if CMTimeGetSeconds(useDur) > 0.05,
                   let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                    try? compAudio.insertTimeRange(CMTimeRange(start: .zero, duration: useDur), of: sysAudio, at: .zero)
                    hasAnyAudio = true
                }
            }
        }

        // 麦克风人声轨
        if settings.includeMicAudio, let micURL = micSourceURL {
            let micAsset = AVURLAsset(url: micURL)
            if let micTrack = try? await micAsset.loadTracks(withMediaType: .audio).first {
                let micDur = (try? await micAsset.load(.duration)) ?? videoDuration
                let useDur = CMTimeMinimum(micDur, videoDuration)
                if CMTimeGetSeconds(useDur) > 0.05,
                   let compMic = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                    try? compMic.insertTimeRange(CMTimeRange(start: .zero, duration: useDur), of: micTrack, at: .zero)
                    hasAnyAudio = true
                }
            }
        }

        // 若无音频直接移动成品视频即可
        if !hasAnyAudio {
            try FileManager.default.moveItem(at: renderedVideoURL, to: finalOutputURL)
            return
        }

        guard let exportSession = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            try FileManager.default.moveItem(at: renderedVideoURL, to: finalOutputURL)
            return
        }
        exportSession.outputURL = finalOutputURL
        exportSession.outputFileType = .mp4
        exportSession.shouldOptimizeForNetworkUse = true

        await withCheckedContinuation { cont in
            exportSession.exportAsynchronously {
                cont.resume()
            }
        }

        // 如果 Passthrough 不支持多音轨混合，回退到最高画质重封装
        if exportSession.status != .completed {
            try? FileManager.default.removeItem(at: finalOutputURL)
            guard let fallback = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
                try FileManager.default.moveItem(at: renderedVideoURL, to: finalOutputURL)
                return
            }
            fallback.outputURL = finalOutputURL
            fallback.outputFileType = .mp4
            await withCheckedContinuation { cont in
                fallback.exportAsynchronously { cont.resume() }
            }
            if fallback.status != .completed {
                throw fallback.error ?? NSError(domain: "StudioRenderer", code: -13, userInfo: [NSLocalizedDescriptionKey: "音频封装失败"])
            }
        }
    }

    // MARK: - CoreImage 图形辅助
    private func makeGradientBackground(preset: BackgroundPreset, size: CGSize) -> CIImage {
        let c = preset.colors
        let filter = CIFilter.linearGradient()
        filter.point0 = CGPoint(x: 0, y: size.height)
        filter.color0 = CIColor(red: c.start.r, green: c.start.g, blue: c.start.b, alpha: 1.0)
        filter.point1 = CGPoint(x: size.width, y: 0)
        filter.color1 = CIColor(red: c.end.r, green: c.end.g, blue: c.end.b, alpha: 1.0)
        return (filter.outputImage ?? CIImage(color: .black))
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    private func makeRoundedMask(rect: CGRect, radius: CGFloat) -> CIImage {
        let gen = CIFilter.roundedRectangleGenerator()
        gen.extent = rect
        gen.radius = Float(min(radius, min(rect.width, rect.height) / 2.0))
        gen.color = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
        return gen.outputImage ?? CIImage(color: .white).cropped(to: rect)
    }

    private func applyMask(image: CIImage, mask: CIImage) -> CIImage {
        let clearBg = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: mask.extent)
        let blend = CIFilter.blendWithAlphaMask()
        blend.inputImage = image
        blend.backgroundImage = clearBg
        blend.maskImage = mask
        return blend.outputImage ?? image
    }

    private func makeDropShadow(mask: CIImage, opacity: Double, blurRadius: CGFloat, offsetY: CGFloat) -> CIImage {
        let black = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: CGFloat(opacity)))
            .cropped(to: mask.extent)
        let maskedBlack = applyMask(image: black, mask: mask)
            .transformed(by: CGAffineTransform(translationX: 0, y: offsetY))
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = maskedBlack
        blur.radius = Float(blurRadius)
        return blur.outputImage ?? maskedBlack
    }

    private func makeClickRipple(center: CGPoint, progress: Double, baseRadius: CGFloat) -> CIImage? {
        let radius = baseRadius * (0.45 + 1.35 * CGFloat(progress))
        let alpha = CGFloat(max(0.0, 1.0 - progress)) * 0.72
        let outerRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        let gen = CIFilter.roundedRectangleGenerator()
        gen.extent = outerRect
        gen.radius = Float(radius)
        gen.color = CIColor(red: 0.95, green: 0.22, blue: 0.28, alpha: alpha)
        return gen.outputImage
    }

    private func composeCameraOverlay(cameraImage: CIImage, outputSize: CGSize, settings: StudioSettings) -> CIImage {
        let outW = outputSize.width
        let outH = outputSize.height
        let margin = outH * 0.045

        let camH = outH * settings.cameraSizeRatio
        let camW: CGFloat = (settings.cameraShape == .circle) ? camH : camH * (4.0 / 3.0)

        let posX: CGFloat
        let posY: CGFloat
        switch settings.cameraCorner {
        case .bottomLeft:
            posX = margin
            posY = margin
        case .bottomRight:
            posX = outW - camW - margin
            posY = margin
        case .topLeft:
            posX = margin
            posY = outH - camH - margin
        case .topRight:
            posX = outW - camW - margin
            posY = outH - camH - margin
        }
        let destRect = CGRect(x: posX, y: posY, width: camW, height: camH)

        // Aspect-Fill 居中裁切摄像头原图
        var cam = cameraImage.transformed(by: CGAffineTransform(translationX: -cameraImage.extent.minX, y: -cameraImage.extent.minY))
        if settings.cameraMirror {
            cam = cam.transformed(by: CGAffineTransform(scaleX: -1, y: 1))
                .transformed(by: CGAffineTransform(translationX: cameraImage.extent.width, y: 0))
        }

        let srcW = cameraImage.extent.width
        let srcH = cameraImage.extent.height
        let scale = max(camW / max(1, srcW), camH / max(1, srcH))
        let scaledW = srcW * scale
        let scaledH = srcH * scale
        let offsetX = posX - (scaledW - camW) / 2.0
        let offsetY = posY - (scaledH - camH) / 2.0

        let positionedCam = cam
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: offsetX, y: offsetY))
            .cropped(to: destRect)

        let radius: CGFloat = (settings.cameraShape == .circle) ? (camH / 2.0) : (24.0 * (outH / 1080.0))
        let mask = makeRoundedMask(rect: destRect, radius: radius)

        // 投影 + 细腻白边描边
        let borderWidth = max(2.0, 3.5 * (outH / 1080.0))
        let borderRect = destRect.insetBy(dx: -borderWidth, dy: -borderWidth)
        let borderMask = makeRoundedMask(rect: borderRect, radius: radius + borderWidth)
        let borderRing = applyMask(
            image: CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 0.85)).cropped(to: borderRect),
            mask: borderMask
        )
        let camShadow = makeDropShadow(mask: borderMask, opacity: 0.45, blurRadius: 18.0 * (outH / 1080.0), offsetY: -6.0 * (outH / 1080.0))
        let maskedCam = applyMask(image: positionedCam, mask: mask)

        return maskedCam
            .composited(over: borderRing)
            .composited(over: camShadow)
    }
}
