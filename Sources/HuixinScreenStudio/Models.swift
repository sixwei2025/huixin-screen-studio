import Foundation
import CoreGraphics
import SwiftUI

// MARK: - 6 套精选背景渐变
enum BackgroundPreset: String, CaseIterable, Identifiable, Codable {
    case huixinCrimson = "汇芯暗红"
    case midnightAurora = "午夜极光"
    case deepOcean = "深海蔚蓝"
    case sunsetAmber = "日落琥珀"
    case slateMinimal = "极简暗岩"
    case pureFrost = "霜白画布"

    var id: String { rawValue }

    var colors: (start: (r: CGFloat, g: CGFloat, b: CGFloat), end: (r: CGFloat, g: CGFloat, b: CGFloat)) {
        switch self {
        case .huixinCrimson:
            return ((0.38, 0.05, 0.11), (0.07, 0.06, 0.09))
        case .midnightAurora:
            return ((0.14, 0.11, 0.36), (0.04, 0.18, 0.28))
        case .deepOcean:
            return ((0.06, 0.20, 0.42), (0.04, 0.08, 0.16))
        case .sunsetAmber:
            return ((0.62, 0.22, 0.16), (0.19, 0.09, 0.24))
        case .slateMinimal:
            return ((0.17, 0.18, 0.21), (0.08, 0.09, 0.11))
        case .pureFrost:
            return ((0.93, 0.94, 0.96), (0.82, 0.85, 0.90))
        }
    }

    var swiftUIGradient: LinearGradient {
        let c = colors
        return LinearGradient(
            colors: [
                Color(red: c.start.r, green: c.start.g, blue: c.start.b),
                Color(red: c.end.r, green: c.end.g, blue: c.end.b)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

enum CameraShape: String, CaseIterable, Identifiable, Codable {
    case circle = "圆形"
    case roundedRect = "圆角矩形"
    var id: String { rawValue }
}

enum CameraCorner: String, CaseIterable, Identifiable, Codable {
    case bottomLeft = "左下"
    case bottomRight = "右下"
    case topLeft = "左上"
    case topRight = "右上"
    var id: String { rawValue }
}

enum ExportResolution: String, CaseIterable, Identifiable, Codable {
    case hd1080 = "1080P (1920×1080)"
    case uhd4K = "4K (3840×2160)"

    var id: String { rawValue }

    var size: CGSize {
        switch self {
        case .hd1080: return CGSize(width: 1920, height: 1080)
        case .uhd4K: return CGSize(width: 3840, height: 2160)
        }
    }

    var bitrate: Int {
        switch self {
        case .hd1080: return 16_000_000
        case .uhd4K: return 36_000_000
        }
    }
}

enum ExportFPS: Int, CaseIterable, Identifiable, Codable {
    case fps30 = 30
    case fps60 = 60
    var id: Int { rawValue }
    var label: String { "\(rawValue) FPS" }
}

// MARK: - 工作室合成与导出参数
struct StudioSettings: Codable, Equatable {
    var background: BackgroundPreset = .huixinCrimson
    var paddingRatio: Double = 0.06          // 0.0 ~ 0.14
    var cornerRadius: Double = 22.0          // 0 ~ 48
    var shadowOpacity: Double = 0.55         // 0 ~ 0.9

    // 露脸参数
    var showCamera: Bool = true
    var cameraShape: CameraShape = .circle
    var cameraCorner: CameraCorner = .bottomLeft
    var cameraSizeRatio: Double = 0.22       // 相对输出高度比例 0.14 ~ 0.34
    var cameraMirror: Bool = true

    // 自动缩放与点击反馈
    var autoZoomEnabled: Bool = true
    var zoomScale: Double = 1.75             // 1.2 ~ 2.4
    var showClickRipple: Bool = true

    // 导出参数
    var exportResolution: ExportResolution = .hd1080
    var exportFPS: ExportFPS = .fps60
    var includeSystemAudio: Bool = true
    var includeMicAudio: Bool = true
}

// MARK: - 鼠标轨迹与点击事件
struct CursorSample: Codable {
    let time: Double      // 相对录制开始的秒数
    let x: Double         // 归一化 0...1 (左到右)
    let y: Double         // 归一化 0...1 (底到顶, 与 CoreImage 一致)
    let isClick: Bool
}

struct ZoomSegment: Identifiable, Codable, Equatable {
    var id = UUID()
    var startTime: Double
    var endTime: Double
    var focusX: Double    // 归一化 0...1 (左到右)
    var focusY: Double    // 归一化 0...1 (底到顶)
    var enabled: Bool = true
}

struct RecordingMetadata: Codable {
    let createdAt: Date
    let duration: Double
    let screenWidth: Int
    let screenHeight: Int
    let hasCamera: Bool
    let hasSystemAudio: Bool
    let hasMicAudio: Bool
    let captureFrame: CGRect
}

struct RecordingSession: Identifiable {
    let id = UUID()
    let directory: URL
    let screenVideoURL: URL
    let cameraVideoURL: URL?
    let micAudioURL: URL?
    let cursorSamples: [CursorSample]
    var zoomSegments: [ZoomSegment]
    let metadata: RecordingMetadata
}

// MARK: - 采集源选项
struct CaptureTarget: Identifiable, Hashable {
    enum Kind: Hashable {
        case display(UInt32)
        case window(UInt32)
    }
    let id: String
    let title: String
    let subtitle: String
    let kind: Kind
    let frame: CGRect
}

struct DeviceOption: Identifiable, Hashable {
    let id: String
    let name: String
}
