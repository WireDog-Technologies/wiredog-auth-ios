import AVFoundation
import SwiftUI

/// The camera, reading QR codes. Nothing is saved or sent.
struct QRScanner: UIViewControllerRepresentable {
    var onText: (String) -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) { controller.onText = onText }

    final class Controller: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onText: (String) -> Void = { _ in }
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "scanner")
        private var preview: AVCaptureVideoPreviewLayer?
        private var last = ""
        private var lastAt = Date.distantPast

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            guard let camera = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            view.layer.addSublayer(layer)
            preview = layer
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            preview?.frame = view.bounds
            guard let connection = preview?.connection, let scene = view.window?.windowScene else { return }
            let angle: CGFloat
            switch scene.interfaceOrientation {
            case .landscapeLeft: angle = 180
            case .landscapeRight: angle = 0
            case .portraitUpsideDown: angle = 270
            default: angle = 90
            }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            queue.async { [session] in if !session.isRunning { session.startRunning() } }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            queue.async { [session] in if session.isRunning { session.stopRunning() } }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            // The same code stays in view for many frames: report it once every two seconds at most.
            guard text != last || Date().timeIntervalSince(lastAt) > 2 else { return }
            last = text
            lastAt = Date()
            onText(text)
        }
    }
}

/// The scanner with four white corner marks and a line of instruction, or the camera-off explanation.
struct ScannerArea: View {
    let instruction: LocalizedStringKey
    var onText: (String) -> Void
    @State private var allowed: Bool?

    var body: some View {
        #if DEMO_DATA
        if Demo.screen != nil {
            DemoCamera(instruction: instruction).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
        } else {
            camera
        }
        #else
        camera
        #endif
    }

    private var camera: some View {
        ZStack {
            if allowed == true {
                QRScanner(onText: onText)
                VStack(spacing: 24) {
                    CornerMarks().frame(width: 240, height: 240)
                    Text(instruction)
                        .wdFont(17)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .shadow(radius: 4)
                }
            } else if allowed == false {
                Hero(icon: .camera, color: WD.text2, title: "The camera is off for this app",
                     message: "Turn it on in Settings, or add the code another way.")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .task {
            allowed = await AVCaptureDevice.requestAccess(for: .video)
        }
    }

    static var cameraDenied: Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        return status == .denied || status == .restricted
    }
}

struct CornerMarks: View {
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height, l: CGFloat = 40, r: CGFloat = 12
            Path { p in
                p.move(to: CGPoint(x: 0, y: l)); p.addLine(to: CGPoint(x: 0, y: r))
                p.addQuadCurve(to: CGPoint(x: r, y: 0), control: .zero); p.addLine(to: CGPoint(x: l, y: 0))
                p.move(to: CGPoint(x: w - l, y: 0)); p.addLine(to: CGPoint(x: w - r, y: 0))
                p.addQuadCurve(to: CGPoint(x: w, y: r), control: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: l))
                p.move(to: CGPoint(x: w, y: h - l)); p.addLine(to: CGPoint(x: w, y: h - r))
                p.addQuadCurve(to: CGPoint(x: w - r, y: h), control: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: w - l, y: h))
                p.move(to: CGPoint(x: l, y: h)); p.addLine(to: CGPoint(x: r, y: h))
                p.addQuadCurve(to: CGPoint(x: 0, y: h - r), control: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: 0, y: h - l))
            }
            .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}
