@preconcurrency import AVFoundation
import CoreMotion
import LockCore
import SwiftUI
import Vision

@MainActor
final class StepWatcher: ObservableObject {
    @Published private(set) var steps = 0
    @Published private(set) var unavailable = !CMPedometer.isStepCountingAvailable()
    private let pedometer = CMPedometer()

    func start() {
        guard !unavailable else { return }
        let began = Date()
        pedometer.startUpdates(from: began) { data, error in
            let taken = data?.numberOfSteps.intValue ?? 0, failed = error != nil
            Task { @MainActor in
                if failed { self.unavailable = true; return }
                // Faster than a sprint is someone shaking the phone.
                self.steps = max(self.steps, min(taken, Int(Date().timeIntervalSince(began) * 3.5)))
            }
        }
    }
    func stop() { pedometer.stopUpdates() }
}

/// Counts reps with the front camera. Frames are looked at once and never saved.
final class RepCamera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    @MainActor @Published private(set) var count = 0
    @MainActor @Published private(set) var seesBody = false
    @MainActor @Published private(set) var unavailable = false
    /// Set once the camera runs. On iPhone Duo it's always the one above the screen in use, open or closed.
    @MainActor @Published private(set) var device: AVCaptureDevice?
    let session = AVCaptureSession()
    private var level: (AVCaptureDevice.RotationCoordinator, NSKeyValueObservation)?
    private let queue = DispatchQueue(label: "reps")
    private var counter: RepCounter // only touched on `queue`

    init(kind: MoveKind) { counter = RepCounter(kind: kind) }

    @MainActor func start() async {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              await AVCaptureDevice.requestAccess(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera) else { unavailable = true; return }
        let output = AVCaptureVideoDataOutput()
        let ok: Bool = await withCheckedContinuation { done in
            queue.async { [self] in
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: queue)
                session.beginConfiguration()
                session.sessionPreset = .vga640x480
                let fits = session.canAddInput(input) && session.canAddOutput(output)
                if fits {
                    session.addInput(input)
                    session.addOutput(output)
                }
                session.commitConfiguration()
                if fits { session.startRunning() }
                done.resume(returning: fits)
            }
        }
        guard ok else { unavailable = true; return }
        device = camera
        // Reps are counted from upright bodies, so the picture stays level however the phone is propped.
        let coordinator = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        level = (coordinator, coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [queue] c, _ in
            let angle = c.videoRotationAngleForHorizonLevelCapture
            queue.async { output.connection(with: .video)?.turn(to: angle) }
        })
    }

    func stop() { queue.async { [session] in session.stopRunning() } }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        let request = VNDetectHumanBodyPoseRequest()
        try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up).perform([request])
        let size = (Double(CVPixelBufferGetWidth(pixels)), Double(CVPixelBufferGetHeight(pixels)))
        let pose = request.results?.first.flatMap { Self.pose($0, size: size) }
        counter.see(pose, now: Date())
        let count = counter.count
        Task { @MainActor in
            if self.count != count { self.count = count }
            if self.seesBody != (pose != nil) { self.seesBody = pose != nil }
        }
    }

    /// The side of the body the camera sees best.
    static func pose(_ body: VNHumanBodyPoseObservation, size: (Double, Double)) -> Pose? {
        guard let p = try? body.recognizedPoints(.all) else { return nil }
        typealias J = VNHumanBodyPoseObservation.JointName
        func side(_ s: J, _ h: J, _ a: J, _ e: J, _ w: J) -> (Pose, Float)? {
            func point(_ j: J) -> Pose.Point? {
                guard let q = p[j], q.confidence > 0.3 else { return nil }
                return .init(q.location.x * size.0, q.location.y * size.1)
            }
            guard let shoulder = point(s), let hip = point(h), let ankle = point(a) else { return nil }
            return (Pose(shoulder: shoulder, hip: hip, ankle: ankle, elbow: point(e), wrist: point(w)),
                    [s, h, a, e, w].reduce(0) { $0 + (p[$1]?.confidence ?? 0) })
        }
        return [side(.leftShoulder, .leftHip, .leftAnkle, .leftElbow, .leftWrist),
                side(.rightShoulder, .rightHip, .rightAnkle, .rightElbow, .rightWrist)]
            .compactMap { $0 }.max { $0.1 < $1.1 }?.0
    }
}

private extension AVCaptureConnection {
    func turn(to angle: CGFloat) { if isVideoRotationAngleSupported(angle) { videoRotationAngle = angle } }
}

struct CameraPreview: UIViewRepresentable {
    @ObservedObject var camera: RepCamera

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        private var level: (AVCaptureDevice.RotationCoordinator, NSKeyValueObservation)?

        func follow(_ device: AVCaptureDevice) {
            guard level == nil else { return }
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
            level = (coordinator, coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] c, _ in
                let angle = c.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async { self?.preview.connection?.turn(to: angle) }
            })
        }
    }
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.session = camera.session
        view.preview.videoGravity = .resizeAspect // show exactly what is being counted
        return view
    }
    func updateUIView(_ view: PreviewView, context: Context) { if let device = camera.device { view.follow(device) } }
}
