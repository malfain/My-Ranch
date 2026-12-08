// MacTrackerLocator — ambil lokasi akurat dari Location Services macOS (Wi-Fi positioning).
// Dipanggil lewat `open` agar izin lokasi tercatat atas nama aplikasi ini.
// Argumen: --out <file> [--timeout <detik>]
// Hasil ditulis ke file: "OK <lat> <lon> <akurasi_meter>" atau "ERR <alasan>".
import AppKit
import CoreLocation

final class Locator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var best: CLLocation?
    private let outPath: String
    private var started = false

    init(outPath: String) {
        self.outPath = outPath
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() {
        guard CLLocationManager.locationServicesEnabled() else {
            return finish(error: "location_services_off")
        }
        handle(status: manager.authorizationStatus)
    }

    private func handle(status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined:
            manager.requestAlwaysAuthorization()
        case .denied, .restricted:
            finish(error: "permission_denied")
        default:
            if !started {
                started = true
                manager.startUpdatingLocation()
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        handle(status: m.authorizationStatus)
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for loc in locations where loc.horizontalAccuracy >= 0 {
            if best == nil || loc.horizontalAccuracy < best!.horizontalAccuracy { best = loc }
        }
        if let b = best, b.horizontalAccuracy <= 30 { finish() }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        if let e = error as? CLError, e.code == .locationUnknown { return } // masih mencari
        if let e = error as? CLError, e.code == .denied { return finish(error: "permission_denied") }
        finish(error: "error_\((error as NSError).code)")
    }

    func finish(error: String? = nil) {
        var line: String
        if let b = best {
            line = String(format: "OK %.6f %.6f %.0f", b.coordinate.latitude, b.coordinate.longitude, b.horizontalAccuracy)
        } else {
            line = "ERR \(error ?? "timeout")"
        }
        line += "\n"
        let tmp = outPath + ".tmp"
        try? line.write(toFile: tmp, atomically: true, encoding: .utf8)
        _ = try? FileManager.default.removeItem(atPath: outPath)
        try? FileManager.default.moveItem(atPath: tmp, toPath: outPath)
        exit(0)
    }
}

var outPath = NSTemporaryDirectory() + "mactracker-location.txt"
var timeout = 25.0
var args = CommandLine.arguments.dropFirst().makeIterator()
while let a = args.next() {
    if a == "--out", let v = args.next() { outPath = v }
    if a == "--timeout", let v = args.next(), let t = Double(v) { timeout = t }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let locator = Locator(outPath: outPath)
DispatchQueue.main.async { locator.start() }
DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { locator.finish(error: "timeout") }
app.run()
