@preconcurrency import AVFoundation
import SwiftUI

/// The camera as a mirror. It runs only while this view is on screen.
struct Mirror: NSViewRepresentable {
    func makeNSView(context: Context) -> CameraView { CameraView() }
    func updateNSView(_ view: CameraView, context: Context) {}
    static func dismantleNSView(_ view: CameraView, coordinator: ()) { view.stop() }

    final class CameraView: NSView {
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "local.notchhub.camera") // starting a camera is slow
        private var isStopped = false

        init() {
            super.init(frame: .zero)
            let picture = AVCaptureVideoPreviewLayer(session: session)
            picture.videoGravity = .resizeAspectFill
            layer = picture
            wantsLayer = true
            Task {
                guard await AVCaptureDevice.requestAccess(for: .video), !isStopped,
                      let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
                session.addInput(input)
                if let connection = picture.connection, connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = true
                }
                queue.async { [session] in session.startRunning() }
            }
        }

        required init?(coder: NSCoder) { nil }

        func stop() {
            isStopped = true
            queue.async { [session] in session.stopRunning() }
        }
    }
}
