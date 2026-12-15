import Foundation
import AppKit
import CoreGraphics

/// 录制期间后台采集鼠标轨迹与点击事件，并自动规划平滑缩放区间
final class CursorTracker {
    private var samples: [CursorSample] = []
    private var startTime: CFAbsoluteTime = 0
    private var captureFrame: CGRect = .zero
    private var timer: DispatchSourceTimer?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private let lock = NSLock()
    private(set) var clickCount: Int = 0
    var onClickCountChanged: ((Int) -> Void)?

    /// 开始追踪（captureFrame 为 ScreenCaptureKit 坐标：原点在主屏左上角）
    func start(captureFrame: CGRect) {
        lock.lock()
        samples.removeAll()
        clickCount = 0
        self.captureFrame = captureFrame
        startTime = CFAbsoluteTimeGetCurrent()
        lock.unlock()

        // 30Hz 轨迹采样
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        t.schedule(deadline: .now(), repeating: .milliseconds(33))
        t.setEventHandler { [weak self] in
            self?.recordPosition(isClick: false)
        }
        t.resume()
        self.timer = t

        // 全局 & 本地鼠标点击监听
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.recordPosition(isClick: true)
            }
            self.localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                self?.recordPosition(isClick: true)
                return event
            }
        }
    }

    func stop() -> [CursorSample] {
        timer?.cancel()
        timer = nil

        DispatchQueue.main.async { [weak self] in
            if let gm = self?.globalMonitor {
                NSEvent.removeMonitor(gm)
                self?.globalMonitor = nil
            }
            if let lm = self?.localMonitor {
                NSEvent.removeMonitor(lm)
                self?.localMonitor = nil
            }
        }

        lock.lock()
        let result = samples
        lock.unlock()
        return result
    }

    private func recordPosition(isClick: Bool) {
        // NSEvent.mouseLocation 原点在主屏左下角（AppKit 坐标）
        // ScreenCaptureKit 的 frame 原点在主屏左上角（Quartz 坐标）
        guard let mainHeight = NSScreen.screens.first?.frame.height else { return }
        let appKitPoint = NSEvent.mouseLocation
        let quartzX = appKitPoint.x
        let quartzY = mainHeight - appKitPoint.y

        guard captureFrame.width > 1, captureFrame.height > 1 else { return }

        let nx = max(0.0, min(1.0, (quartzX - captureFrame.minX) / captureFrame.width))
        // CoreImage 原点在底部，所以将 Quartz (top=0) 翻转回 bottom=0
        let nyFromTop = max(0.0, min(1.0, (quartzY - captureFrame.minY) / captureFrame.height))
        let ny = 1.0 - nyFromTop

        let elapsed = max(0.0, CFAbsoluteTimeGetCurrent() - startTime)
        let sample = CursorSample(time: elapsed, x: nx, y: ny, isClick: isClick)

        lock.lock()
        samples.append(sample)
        if isClick {
            clickCount += 1
            let current = clickCount
            lock.unlock()
            DispatchQueue.main.async { [weak self] in
                self?.onClickCountChanged?(current)
            }
        } else {
            lock.unlock()
        }
    }
}

// MARK: - 自动缩放规划与平滑插值引擎
enum ZoomPlanner {
    static let zoomInDuration: Double = 0.35
    static let zoomOutDuration: Double = 0.45
    static let holdDuration: Double = 1.80
    static let mergeGap: Double = 1.60

    /// 将离散的鼠标点击自动聚类为丝滑的缩放片段
    static func buildSegments(from samples: [CursorSample], totalDuration: Double) -> [ZoomSegment] {
        let clicks = samples.filter { $0.isClick }.sorted { $0.time < $1.time }
        guard !clicks.isEmpty else { return [] }

        var segments: [ZoomSegment] = []
        for click in clicks {
            let start = max(0.0, click.time - 0.15)
            let end = min(totalDuration, click.time + holdDuration)

            if var last = segments.last, start <= last.endTime + mergeGap {
                // 合并邻近点击，延长时间并平滑偏移焦点
                last.endTime = max(last.endTime, end)
                last.focusX = last.focusX * 0.4 + click.x * 0.6
                last.focusY = last.focusY * 0.4 + click.y * 0.6
                segments[segments.count - 1] = last
            } else {
                segments.append(
                    ZoomSegment(
                        startTime: start,
                        endTime: end,
                        focusX: click.x,
                        focusY: click.y,
                        enabled: true
                    )
                )
            }
        }
        return segments
    }

    struct ZoomState {
        let scale: Double
        let focusX: Double
        let focusY: Double
    }

    /// 计算任意时刻 t 的当前缩放倍率与焦点坐标（带三次缓动）
    static func state(at time: Double, segments: [ZoomSegment], targetScale: Double, enabled: Bool) -> ZoomState {
        guard enabled, targetScale > 1.01 else {
            return ZoomState(scale: 1.0, focusX: 0.5, focusY: 0.5)
        }

        for seg in segments where seg.enabled {
            let enterEnd = seg.startTime + zoomInDuration
            let exitStart = max(enterEnd, seg.endTime - zoomOutDuration)

            if time >= seg.startTime && time <= seg.endTime {
                let progress: Double
                if time < enterEnd {
                    let u = (time - seg.startTime) / max(0.01, zoomInDuration)
                    progress = easeOutCubic(u)
                } else if time > exitStart {
                    let u = (time - exitStart) / max(0.01, seg.endTime - exitStart)
                    progress = 1.0 - easeInOutCubic(u)
                } else {
                    progress = 1.0
                }

                let currentScale = 1.0 + (targetScale - 1.0) * progress
                let fx = 0.5 + (seg.focusX - 0.5) * progress
                let fy = 0.5 + (seg.focusY - 0.5) * progress
                return ZoomState(scale: currentScale, focusX: fx, focusY: fy)
            }
        }

        return ZoomState(scale: 1.0, focusX: 0.5, focusY: 0.5)
    }

    /// 查找距离当前时刻最近的点击事件（用于绘制 0.38s 点击波纹）
    static func activeClickRipple(at time: Double, samples: [CursorSample]) -> (x: Double, y: Double, progress: Double)? {
        let rippleDuration = 0.38
        for s in samples.reversed() where s.isClick {
            let dt = time - s.time
            if dt >= 0 && dt <= rippleDuration {
                return (s.x, s.y, dt / rippleDuration)
            }
            if s.time < time - rippleDuration {
                break
            }
        }
        return nil
    }

    private static func easeOutCubic(_ x: Double) -> Double {
        let t = max(0.0, min(1.0, x))
        return 1.0 - pow(1.0 - t, 3.0)
    }

    private static func easeInOutCubic(_ x: Double) -> Double {
        let t = max(0.0, min(1.0, x))
        return t < 0.5 ? 4.0 * t * t * t : 1.0 - pow(-2.0 * t + 2.0, 3.0) / 2.0
    }
}
