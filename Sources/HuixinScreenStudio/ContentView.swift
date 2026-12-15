import SwiftUI
import AVFoundation

// MARK: - 品牌色与视觉规范
private extension Color {
    static let huixinRed = Color(red: 0.82, green: 0.08, blue: 0.21)
    static let huixinRedHover = Color(red: 0.90, green: 0.12, blue: 0.25)
    static let studioBg = Color(red: 0.07, green: 0.07, blue: 0.09)
    static let panelBg = Color(red: 0.11, green: 0.11, blue: 0.14)
    static let cardBg = Color.white.opacity(0.055)
    static let subtleBorder = Color.white.opacity(0.09)
}

// MARK: - 原生摄像头预览桥接
struct CameraPreviewRepresentable: NSViewRepresentable {
    let session: AVCaptureSession
    let mirrored: Bool

    func makeNSView(context: Context) -> PreviewHostView {
        let view = PreviewHostView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateNSView(_ nsView: PreviewHostView, context: Context) {
        nsView.previewLayer.session = session
        if let conn = nsView.previewLayer.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = mirrored
        }
    }

    final class PreviewHostView: NSView {
        let previewLayer = AVCaptureVideoPreviewLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer = previewLayer
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
    }
}

// MARK: - 主界面
struct ContentView: View {
    @ObservedObject var vm: StudioViewModel

    var body: some View {
        ZStack {
            Color.studioBg.ignoresSafeArea()

            switch vm.mode {
            case .setup:
                setupView
            case .recording:
                recordingView
            case .editor:
                editorView
            }
        }
        .preferredColorScheme(.dark)
        .tint(Color.huixinRed)
        .onAppear {
            vm.onAppear()
        }
    }

    // MARK: - 1. 录制准备界面
    private var setupView: some View {
        VStack(spacing: 0) {
            // 沉浸式顶栏（左侧留出红黄绿窗口按钮安全区）
            HStack(spacing: 14) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9)
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.88, green: 0.10, blue: 0.24), Color(red: 0.54, green: 0.04, blue: 0.13)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 30, height: 30)
                        Circle()
                            .stroke(Color.white.opacity(0.9), lineWidth: 2.2)
                            .frame(width: 16, height: 16)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 7, height: 7)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("汇芯录屏")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                        Text("Mac 原生高清露脸 · 自动缩放 · 硬件加速")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.48))
                    }
                }
                .padding(.leading, 72)

                Spacer()

                // 权限状态胶囊组
                HStack(spacing: 8) {
                    permissionPill(title: "录屏", granted: vm.permissions.screenRecordingGranted) {
                        vm.permissions.requestScreenRecording()
                    }
                    permissionPill(title: "摄像头", granted: vm.permissions.cameraGranted) {
                        vm.permissions.requestCamera()
                    }
                    permissionPill(title: "麦克风", granted: vm.permissions.microphoneGranted) {
                        vm.permissions.requestMicrophone()
                    }

                    Button {
                        Task {
                            await vm.refreshTargets(forceQuery: true)
                            vm.cameraManager.refreshDevices()
                            vm.applyDefaultDevices()
                            vm.updateCameraPreview()
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.75))
                            .frame(width: 28, height: 26)
                            .background(Color.cardBg)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(Color.subtleBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("刷新权限与设备列表")
                }
            }
            .padding(.trailing, 20)
            .padding(.top, 12)
            .padding(.bottom, 12)
            .background(Color.white.opacity(0.02))

            Rectangle()
                .fill(Color.subtleBorder)
                .frame(height: 1)

            // 中央主画布区域
            VStack(spacing: 12) {
                ZStack {
                    // 精选渐变背景
                    vm.settings.background.swiftUIGradient
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(Color.white.opacity(0.14), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)

                    // 模拟圆角屏幕窗口
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.black.opacity(0.56))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Color.white.opacity(0.10), lineWidth: 1)
                        )
                        .overlay {
                            if !vm.permissions.screenRecordingGranted || vm.captureTargets.isEmpty {
                                VStack(spacing: 14) {
                                    Image(systemName: "lock.display")
                                        .font(.system(size: 34, weight: .light))
                                        .foregroundColor(.white.opacity(0.85))
                                    Text("首次使用需开启「屏幕录制」权限")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(.white)
                                    Text("在系统设置中勾选「汇芯录屏」后，点击下方「重启应用生效」即可开始录制")
                                        .font(.system(size: 12))
                                        .foregroundColor(.white.opacity(0.58))
                                    HStack(spacing: 10) {
                                        Button {
                                            vm.permissions.requestScreenRecording()
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "gearshape.fill")
                                                    .font(.system(size: 12))
                                                Text("打开系统设置")
                                                    .font(.system(size: 12, weight: .semibold))
                                            }
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 8)
                                            .background(Color.huixinRed)
                                            .foregroundColor(.white)
                                            .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            vm.relaunchApp()
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "arrow.clockwise.circle.fill")
                                                    .font(.system(size: 12))
                                                Text("已开启？重启生效")
                                                    .font(.system(size: 12, weight: .semibold))
                                            }
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 8)
                                            .background(Color.white.opacity(0.12))
                                            .foregroundColor(.white)
                                            .clipShape(Capsule())
                                            .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.top, 2)
                                }
                                .padding(24)
                            } else {
                                VStack(spacing: 10) {
                                    Image(systemName: "macwindow")
                                        .font(.system(size: 34, weight: .light))
                                        .foregroundColor(.white.opacity(0.8))
                                    Text(selectedTargetTitle)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text("点击右下角「开始高清录制」后主窗口自动收起，点 Mac 顶部菜单栏红点随时停止")
                                        .font(.system(size: 12))
                                        .foregroundColor(.white.opacity(0.55))
                                }
                                .padding(24)
                            }
                        }
                        .padding(34)

                    // 实时露脸画中画预览
                    if vm.enableCamera {
                        cameraPreviewBubble
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: bubbleAlignment)
                            .padding(22)
                    }
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)

                // 画布下方极简快调悬浮条（6 套背景 + 露脸位置/形状/镜像）
                HStack(spacing: 16) {
                    // 6 套背景色点
                    HStack(spacing: 7) {
                        Text("背景")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.5))
                        ForEach(BackgroundPreset.allCases) { preset in
                            Button {
                                vm.settings.background = preset
                            } label: {
                                Circle()
                                    .fill(preset.swiftUIGradient)
                                    .frame(width: 18, height: 18)
                                    .overlay(
                                        Circle()
                                            .stroke(
                                                vm.settings.background == preset ? Color.white : Color.white.opacity(0.2),
                                                lineWidth: vm.settings.background == preset ? 2 : 1
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(preset.rawValue)
                        }
                    }

                    Divider().frame(height: 14).opacity(0.25)

                    // 露脸形状
                    HStack(spacing: 6) {
                        Text("露脸形状")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.5))
                        HStack(spacing: 3) {
                            ForEach(CameraShape.allCases) { shape in
                                pillOptionButton(
                                    title: shape.rawValue,
                                    selected: vm.settings.cameraShape == shape
                                ) {
                                    vm.settings.cameraShape = shape
                                }
                            }
                        }
                        .padding(2)
                        .background(Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }

                    Divider().frame(height: 14).opacity(0.25)

                    // 露脸四角位置
                    HStack(spacing: 6) {
                        Text("位置")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.5))
                        HStack(spacing: 3) {
                            ForEach(CameraCorner.allCases) { corner in
                                pillOptionButton(
                                    title: corner.rawValue,
                                    selected: vm.settings.cameraCorner == corner
                                ) {
                                    vm.settings.cameraCorner = corner
                                }
                            }
                        }
                        .padding(2)
                        .background(Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }

                    Spacer()

                    // 镜像切换
                    Button {
                        vm.settings.cameraMirror.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                .font(.system(size: 11))
                            Text("镜像")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(vm.settings.cameraMirror ? Color.white.opacity(0.14) : Color.white.opacity(0.04))
                        .foregroundColor(vm.settings.cameraMirror ? .white : .white.opacity(0.5))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.035))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.subtleBorder, lineWidth: 1)
                )
            }
            .padding(.horizontal, 26)
            .padding(.top, 18)
            .padding(.bottom, 14)

            // 底部控制坞（三列严格等宽 + 统一暗红交互）
            VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    // 1. 录制区域
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "display")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white.opacity(0.65))
                            Text("录制区域")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.85))
                            Spacer()
                        }
                        .frame(height: 20)

                        if vm.captureTargets.isEmpty {
                            Button {
                                vm.permissions.requestScreenRecording()
                            } label: {
                                HStack {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 11))
                                        .foregroundColor(.orange)
                                    Text("未获取屏幕 · 点击授权")
                                        .font(.system(size: 12))
                                        .foregroundColor(.white.opacity(0.8))
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background(Color.white.opacity(0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(Color.orange.opacity(0.4), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        } else {
                            Picker("", selection: $vm.selectedTargetID) {
                                ForEach(vm.captureTargets) { target in
                                    Text(target.title).tag(target.id)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: 30)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    // 2. 露脸摄像头
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "video.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(vm.enableCamera ? Color.huixinRed : .white.opacity(0.4))
                            Text("露脸摄像头")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.85))
                            Spacer()
                            Toggle("", isOn: $vm.enableCamera)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .onChange(of: vm.enableCamera) { vm.updateCameraPreview() }
                        }
                        .frame(height: 20)

                        Picker("", selection: $vm.selectedCameraID) {
                            ForEach(vm.cameraManager.availableCameras) { cam in
                                Text(cam.name).tag(cam.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .disabled(!vm.enableCamera || vm.cameraManager.availableCameras.isEmpty)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: 30)
                        .onChange(of: vm.selectedCameraID) { vm.updateCameraPreview() }
                    }
                    .frame(maxWidth: .infinity)

                    // 3. 麦克风
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(vm.enableMic ? Color.huixinRed : .white.opacity(0.4))
                            Text("麦克风")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.85))
                            Spacer()
                            Toggle("", isOn: $vm.enableMic)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .onChange(of: vm.enableMic) { vm.updateCameraPreview() }
                        }
                        .frame(height: 20)

                        Picker("", selection: $vm.selectedMicID) {
                            ForEach(vm.cameraManager.availableMicrophones) { mic in
                                Text(mic.name).tag(mic.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .disabled(!vm.enableMic || vm.cameraManager.availableMicrophones.isEmpty)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: 30)
                        .onChange(of: vm.selectedMicID) { vm.updateCameraPreview() }

                        // 实时麦克风音量电平条（开录前说话即可确认收音正常）
                        if vm.enableMic {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.white.opacity(0.08))
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [Color.green, Color.yellow, Color.huixinRed],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: max(4, geo.size.width * CGFloat(vm.cameraManager.micLevel)))
                                        .animation(.linear(duration: 0.06), value: vm.cameraManager.micLevel)
                                }
                            }
                            .frame(height: 5)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                Rectangle()
                    .fill(Color.subtleBorder)
                    .frame(height: 1)

                // 底行功能芯片 + 主录制按钮
                HStack(spacing: 10) {
                    featureChip(
                        icon: "speaker.wave.2.fill",
                        title: "系统内录声音",
                        isOn: $vm.enableSystemAudio
                    )

                    featureChip(
                        icon: "plus.magnifyingglass",
                        title: "点击自动缩放",
                        isOn: $vm.settings.autoZoomEnabled
                    )

                    featureChip(
                        icon: "cursorarrow.click.2",
                        title: "点击红圈波纹",
                        isOn: $vm.settings.showClickRipple
                    )

                    Spacer()

                    Button {
                        vm.startRecording()
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 9, height: 9)
                            Text("开始高清录制")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.88, green: 0.10, blue: 0.24), Color(red: 0.68, green: 0.05, blue: 0.16)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .shadow(color: Color.huixinRed.opacity(0.45), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .background(Color.panelBg)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleBorder, lineWidth: 1)
            )
            .padding(.horizontal, 26)
            .padding(.bottom, 20)
        }
    }

    // MARK: - 2. 录制中视图
    private var recordingView: some View {
        VStack(spacing: 22) {
            HStack(spacing: 10) {
                Circle()
                    .fill(Color.huixinRed)
                    .frame(width: 14, height: 14)
                    .shadow(color: Color.huixinRed, radius: 8)
                Text("正在高清录制中")
                    .font(.system(size: 20, weight: .bold))
            }

            Text(StudioViewModel.formatTime(vm.elapsedSeconds))
                .font(.system(size: 52, weight: .bold, design: .monospaced))

            Text("已捕获 \(vm.recordedClicks) 次鼠标点击（停止后自动生成平滑缩放）")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.6))

            Button {
                vm.stopRecording()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "stop.fill")
                    Text("停止录制并进入预览")
                        .font(.system(size: 15, weight: .bold))
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
                .background(Color.huixinRed)
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .shadow(color: Color.huixinRed.opacity(0.45), radius: 12, y: 4)
            }
            .buttonStyle(.plain)
        }
        .padding(40)
    }

    // MARK: - 3. 后期预览与硬件加速导出视图
    private var editorView: some View {
        VStack(spacing: 0) {
            // 顶栏
            HStack(spacing: 12) {
                Button {
                    vm.returnToSetup()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("重新录制")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.cardBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.subtleBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .padding(.leading, 72)

                Text(vm.statusMessage)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)

                Spacer()

                if vm.isExporting {
                    HStack(spacing: 10) {
                        ProgressView(value: vm.exportProgress)
                            .frame(width: 150)
                        Text("\(Int(vm.exportProgress * 100))%")
                            .font(.system(size: 12, design: .monospaced))
                    }
                } else {
                    Button {
                        vm.exportCurrentSession()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up.fill")
                                .font(.system(size: 12))
                            Text("导出高清 MP4")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(Color.huixinRed)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .shadow(color: Color.huixinRed.opacity(0.35), radius: 8, y: 3)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.trailing, 20)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.02))

            Rectangle().fill(Color.subtleBorder).frame(height: 1)

            HStack(spacing: 0) {
                // 左侧：实时合成画布 + 时间轴
                VStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.black)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color.subtleBorder, lineWidth: 1)
                            )
                        if let img = vm.previewImage {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        } else {
                            ProgressView("渲染预览帧...")
                        }
                    }
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .padding(.horizontal, 22)
                    .padding(.top, 18)

                    if let session = vm.currentSession {
                        VStack(spacing: 10) {
                            HStack(spacing: 12) {
                                Button {
                                    vm.togglePreviewPlayback()
                                } label: {
                                    Image(systemName: vm.isPlayingPreview ? "pause.fill" : "play.fill")
                                        .font(.system(size: 13))
                                        .frame(width: 32, height: 32)
                                        .background(Color.cardBg)
                                        .clipShape(Circle())
                                        .overlay(Circle().stroke(Color.subtleBorder, lineWidth: 1))
                                }
                                .buttonStyle(.plain)

                                Text(StudioViewModel.formatTime(vm.previewTime))
                                    .font(.system(size: 12, design: .monospaced))

                                Slider(
                                    value: $vm.previewTime,
                                    in: 0...max(0.1, session.metadata.duration)
                                )
                                .onChange(of: vm.previewTime) {
                                    if !vm.isPlayingPreview {
                                        vm.requestPreviewRender()
                                    }
                                }

                                Text(StudioViewModel.formatTime(session.metadata.duration))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.55))
                            }

                            if !session.zoomSegments.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        Text("自动缩放区间:")
                                            .font(.system(size: 11))
                                            .foregroundColor(.white.opacity(0.5))
                                        ForEach(Array(session.zoomSegments.enumerated()), id: \.element.id) { idx, seg in
                                            Button {
                                                vm.toggleZoomSegment(seg.id)
                                            } label: {
                                                Text("#\(idx + 1)  \(StudioViewModel.formatTime(seg.startTime))–\(StudioViewModel.formatTime(seg.endTime))")
                                                    .font(.system(size: 11, weight: .medium))
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 4)
                                                    .background(seg.enabled ? Color.huixinRed.opacity(0.88) : Color.white.opacity(0.07))
                                                    .foregroundColor(.white)
                                                    .clipShape(Capsule())
                                            }
                                            .buttonStyle(.plain)
                                            .help("点击开启或关闭该处自动缩放")
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 22)
                        .padding(.bottom, 18)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Rectangle().fill(Color.subtleBorder).frame(width: 1)

                // 右侧参数栏
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        // 背景风格（6 套）
                        VStack(alignment: .leading, spacing: 8) {
                            Text("背景画布（6 套）")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.6))
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                ForEach(BackgroundPreset.allCases) { preset in
                                    Button {
                                        vm.settings.background = preset
                                        vm.requestPreviewRender()
                                    } label: {
                                        VStack(spacing: 4) {
                                            RoundedRectangle(cornerRadius: 8)
                                                .fill(preset.swiftUIGradient)
                                                .frame(height: 36)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 8)
                                                        .stroke(vm.settings.background == preset ? Color.white : Color.white.opacity(0.12), lineWidth: vm.settings.background == preset ? 2 : 1)
                                                )
                                            Text(preset.rawValue)
                                                .font(.system(size: 10))
                                                .foregroundColor(.white.opacity(0.82))
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // 画面边距与圆角
                        VStack(alignment: .leading, spacing: 8) {
                            Text("屏幕外观")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.6))
                            labeledSlider(title: "边距", value: $vm.settings.paddingRatio, range: 0.0...0.14)
                            labeledSlider(title: "圆角", value: $vm.settings.cornerRadius, range: 0...44)
                            labeledSlider(title: "阴影", value: $vm.settings.shadowOpacity, range: 0...0.85)
                        }

                        Rectangle().fill(Color.subtleBorder).frame(height: 1)

                        // 露脸控制
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("显示露脸画中画", isOn: $vm.settings.showCamera)
                                .font(.system(size: 12, weight: .semibold))
                                .onChange(of: vm.settings.showCamera) { vm.requestPreviewRender() }

                            if vm.settings.showCamera {
                                HStack(spacing: 4) {
                                    ForEach(CameraShape.allCases) { s in
                                        pillOptionButton(title: s.rawValue, selected: vm.settings.cameraShape == s) {
                                            vm.settings.cameraShape = s
                                            vm.requestPreviewRender()
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                }
                                .padding(3)
                                .background(Color.white.opacity(0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 8))

                                HStack(spacing: 4) {
                                    ForEach(CameraCorner.allCases) { c in
                                        pillOptionButton(title: c.rawValue, selected: vm.settings.cameraCorner == c) {
                                            vm.settings.cameraCorner = c
                                            vm.requestPreviewRender()
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                }
                                .padding(3)
                                .background(Color.white.opacity(0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 8))

                                labeledSlider(title: "大小", value: $vm.settings.cameraSizeRatio, range: 0.14...0.34)

                                Toggle("摄像头水平镜像", isOn: $vm.settings.cameraMirror)
                                    .font(.system(size: 12))
                                    .onChange(of: vm.settings.cameraMirror) { vm.requestPreviewRender() }
                            }
                        }

                        Rectangle().fill(Color.subtleBorder).frame(height: 1)

                        // 自动缩放
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle("点击自动平滑缩放", isOn: $vm.settings.autoZoomEnabled)
                                .font(.system(size: 12, weight: .semibold))
                                .onChange(of: vm.settings.autoZoomEnabled) { vm.requestPreviewRender() }

                            if vm.settings.autoZoomEnabled {
                                labeledSlider(title: "倍率 \(String(format: "%.1fx", vm.settings.zoomScale))", value: $vm.settings.zoomScale, range: 1.2...2.4)
                            }

                            Toggle("点击红圈波纹", isOn: $vm.settings.showClickRipple)
                                .font(.system(size: 12))
                                .onChange(of: vm.settings.showClickRipple) { vm.requestPreviewRender() }
                        }

                        Rectangle().fill(Color.subtleBorder).frame(height: 1)

                        // 导出规格
                        VStack(alignment: .leading, spacing: 10) {
                            Text("导出规格")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.6))

                            Picker("分辨率", selection: $vm.settings.exportResolution) {
                                ForEach(ExportResolution.allCases) { r in Text(r.rawValue).tag(r) }
                            }
                            .pickerStyle(.menu)

                            HStack(spacing: 4) {
                                ForEach(ExportFPS.allCases) { f in
                                    pillOptionButton(title: f.label, selected: vm.settings.exportFPS == f) {
                                        vm.settings.exportFPS = f
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .padding(3)
                            .background(Color.white.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                            Toggle("包含系统声音", isOn: $vm.settings.includeSystemAudio)
                                .font(.system(size: 12))
                            Toggle("包含麦克风人声", isOn: $vm.settings.includeMicAudio)
                                .font(.system(size: 12))
                        }

                        if let err = vm.errorMessage {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundColor(.orange)
                        }
                    }
                    .padding(16)
                }
                .frame(width: 288)
                .background(Color.panelBg.opacity(0.75))
            }
        }
    }

    // MARK: - 精致组件
    private var selectedTargetTitle: String {
        vm.captureTargets.first(where: { $0.id == vm.selectedTargetID })?.title ?? "等待选择录制屏幕"
    }

    private var bubbleAlignment: Alignment {
        switch vm.settings.cameraCorner {
        case .bottomLeft: return .bottomLeading
        case .bottomRight: return .bottomTrailing
        case .topLeft: return .topLeading
        case .topRight: return .topTrailing
        }
    }

    @ViewBuilder
    private var cameraPreviewBubble: some View {
        let size: CGFloat = 114
        let width: CGFloat = vm.settings.cameraShape == .circle ? size : size * 4.0 / 3.0
        let cornerRadius: CGFloat = vm.settings.cameraShape == .circle ? size / 2.0 : 16

        ZStack {
            if vm.cameraManager.isPreviewRunning {
                CameraPreviewRepresentable(session: vm.cameraManager.previewSession, mirrored: vm.settings.cameraMirror)
            } else {
                Button {
                    vm.permissions.requestCamera()
                } label: {
                    ZStack {
                        Color.black.opacity(0.75)
                        VStack(spacing: 5) {
                            Image(systemName: "video.badge.plus")
                                .font(.system(size: 20))
                                .foregroundColor(.white.opacity(0.85))
                            Text(vm.permissions.cameraGranted ? "启动中..." : "点此开启摄像头")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.75))
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: width, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color.white.opacity(0.88), lineWidth: 2.5)
        )
        .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
    }

    private func permissionPill(title: String, granted: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(granted ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(granted ? "\(title)已开" : "开启\(title)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(granted ? .white.opacity(0.78) : .orange)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(granted ? Color.cardBg : Color.orange.opacity(0.12))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(granted ? Color.subtleBorder : Color.orange.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(granted ? "\(title)权限已开启" : "点击授权\(title)权限")
    }

    private func featureChip(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isOn.wrappedValue ? Color.huixinRed.opacity(0.18) : Color.white.opacity(0.04))
            .foregroundColor(isOn.wrappedValue ? .white : .white.opacity(0.52))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isOn.wrappedValue ? Color.huixinRed.opacity(0.65) : Color.subtleBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func pillOptionButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(selected ? Color.huixinRed : Color.clear)
                .foregroundColor(selected ? .white : .white.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
    }

    private func labeledSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.8))
                .frame(width: 64, alignment: .leading)
            Slider(value: value, in: range)
                .onChange(of: value.wrappedValue) {
                    vm.requestPreviewRender()
                }
        }
    }
}
