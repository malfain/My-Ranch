// MacTrackerCamera — ambil satu foto dari webcam (tanpa perlu Homebrew).
// Dipanggil lewat `open` agar izin Kamera tercatat atas nama aplikasi ini.
// Argumen: --photo <file.jpg> --status <file> [--timeout <detik>]
// Status ditulis ke file: "OK" atau "ERR <alasan>".
import AppKit
import AVFoundation

final class Camera: NSObject, AVCapturePhotoCaptureDelegate {
    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let photoPath: String
    private let statusPath: String

    init(photoPath: String, statusPath: String) {
        self.photoPath = photoPath
        self.statusPath = statusPath
        super.init()
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setup()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async { ok ? self.setup() : self.finish("ERR permission_denied") }
            }
        default:
            finish("ERR permission_denied")
        }
    }

    private func setup() {
        guard let device = AVCaptureDevice.default(for: .video) else { return finish("ERR no_camera") }
        guard let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input), session.canAddOutput(output) else {
            return finish("ERR camera_busy")
        }
        session.beginConfiguration()
        session.sessionPreset = .photo
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        DispatchQueue.global(qos: .userInitiated).async {
            self.session.startRunning()
            // beri waktu kamera menyesuaikan cahaya, supaya foto tidak gelap
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                self.output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation(),
              let rep = NSBitmapImageRep(data: data),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
            return finish("ERR capture_failed")
        }
        do {
            try jpeg.write(to: URL(fileURLWithPath: photoPath))
            finish("OK")
        } catch {
            finish("ERR write_failed")
        }
    }

    func finish(_ status: String) {
        if session.isRunning { session.stopRunning() }
        let tmp = statusPath + ".tmp"
        try? (status + "\n").write(toFile: tmp, atomically: true, encoding: .utf8)
        _ = try? FileManager.default.removeItem(atPath: statusPath)
        try? FileManager.default.moveItem(atPath: tmp, toPath: statusPath)
        exit(0)
    }
}

var photoPath = NSTemporaryDirectory() + "mactracker-photo.jpg"
var statusPath = NSTemporaryDirectory() + "mactracker-photo.status"
var timeout = 20.0
var args = CommandLine.arguments.dropFirst().makeIterator()
while let a = args.next() {
    if a == "--photo", let v = args.next() { photoPath = v }
    if a == "--status", let v = args.next() { statusPath = v }
    if a == "--timeout", let v = args.next(), let t = Double(v) { timeout = t }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let camera = Camera(photoPath: photoPath, statusPath: statusPath)
DispatchQueue.main.async { camera.start() }
DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { camera.finish("ERR timeout") }
app.run()
