import AVFoundation
import SwiftUI
import UIKit

/// 极简相机：预览 + 拍高清照片。模拟器没有相机，isAvailable 为 false，界面会只显示相册入口。
@Observable
final class CameraController: NSObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "camera.session")
    @ObservationIgnored private var continuation: CheckedContinuation<UIImage?, Never>?

    var isAvailable = false
    var permissionDenied = false

    @MainActor func start() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { permissionDenied = true; return }
        case .authorized: break
        default: permissionDenied = true; return
        }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { return }

        let session = self.session, output = self.output
        let ok: Bool = await withCheckedContinuation { cont in
            queue.async {
                session.beginConfiguration()
                session.sessionPreset = .photo
                if session.inputs.isEmpty, session.canAddInput(input) { session.addInput(input) }
                if session.outputs.isEmpty, session.canAddOutput(output) { session.addOutput(output) }
                output.maxPhotoQualityPrioritization = .quality
                session.commitConfiguration()
                session.startRunning()
                cont.resume(returning: session.isRunning)
            }
        }
        isAvailable = ok
    }

    func stop() {
        let session = self.session
        queue.async { session.stopRunning() }
    }

    @MainActor func capture() async -> UIImage? {
        guard isAvailable else { return nil }
        return await withCheckedContinuation { cont in
            continuation = cont
            let settings = AVCapturePhotoSettings()
            settings.photoQualityPrioritization = .quality
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap(UIImage.init(data:))
        continuation?.resume(returning: image)
        continuation = nil
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
