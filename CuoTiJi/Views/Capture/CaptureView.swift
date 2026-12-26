import SwiftUI
import PhotosUI

struct PickedImage: Identifiable, Hashable {
    let id = UUID()
    let image: UIImage
}

/// 拍照录入：取景框引导 + 提示文案 + 拍照 / 相册选图，选好后进入分析确认页
struct CaptureView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var camera = CameraController()
    @State private var photoItem: PhotosPickerItem?
    @State private var picked: PickedImage?
    @State private var isCapturing = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if camera.isAvailable {
                    CameraPreview(session: camera.session).ignoresSafeArea()
                } else {
                    unavailableHint
                }
                viewfinder
                VStack {
                    tipBanner
                    Spacer()
                    controls
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").foregroundStyle(.white)
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .task { await camera.start() }
            .onDisappear { camera.stop() }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        picked = PickedImage(image: img)
                    }
                    photoItem = nil
                }
            }
            .navigationDestination(item: $picked) { p in
                AnalysisReviewView(image: p.image) { dismiss() }
            }
        }
    }

    private var tipBanner: some View {
        Text("把题目和孩子的作答过程一起拍进来")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(.top, 8)
    }

    /// 取景框：A4 比例的四角框
    private var viewfinder: some View {
        GeometryReader { geo in
            let w = geo.size.width * 0.88
            let h = min(w * 1.414, geo.size.height * 0.68)
            let rect = CGRect(x: (geo.size.width - w) / 2, y: (geo.size.height - h) / 2 - 20, width: w, height: h)
            ZStack {
                CornerBrackets()
                    .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                Text("整页拍摄，可包含多道题")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                    .position(x: rect.midX, y: rect.maxY + 16)
            }
        }
        .allowsHitTesting(false)
    }

    private var controls: some View {
        HStack {
            PhotosPicker(selection: $photoItem, matching: .images) {
                VStack(spacing: 4) {
                    Image(systemName: "photo.on.rectangle").font(.title2)
                    Text("相册").font(.caption)
                }
                .foregroundStyle(.white)
                .frame(width: 70)
            }
            Spacer()
            Button {
                isCapturing = true
                Task {
                    if let img = await camera.capture() { picked = PickedImage(image: img) }
                    isCapturing = false
                }
            } label: {
                ZStack {
                    Circle().fill(.white).frame(width: 68, height: 68)
                    Circle().stroke(.white, lineWidth: 4).frame(width: 80, height: 80)
                }
            }
            .disabled(!camera.isAvailable || isCapturing)
            .opacity(camera.isAvailable ? 1 : 0.3)
            Spacer()
            Color.clear.frame(width: 70, height: 1)
        }
        .padding(.horizontal, 30)
        .padding(.bottom, 30)
    }

    private var unavailableHint: some View {
        VStack(spacing: 8) {
            Image(systemName: "camera.metering.unknown").font(.largeTitle)
            Text(camera.permissionDenied ? "没有相机权限，请在系统设置中开启，或从相册选图" : "相机不可用（模拟器），请从相册选图")
                .font(.footnote)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white.opacity(0.7))
        .padding(40)
    }
}

/// 取景框四个角
struct CornerBrackets: Shape {
    func path(in r: CGRect) -> Path {
        let l: CGFloat = 32
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + l)); p.addLine(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + l, y: r.minY))
        p.move(to: CGPoint(x: r.maxX - l, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + l))
        p.move(to: CGPoint(x: r.maxX, y: r.maxY - l)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX - l, y: r.maxY))
        p.move(to: CGPoint(x: r.minX + l, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY - l))
        return p
    }
}
