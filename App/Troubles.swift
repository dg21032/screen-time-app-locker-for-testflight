import Foundation
import MetricKit

/// iOS tells an app, the next time it runs, why it was closed or how long it froze. Testers see that in the log in Settings.
/// It never leaves the phone.
final class Troubles: NSObject, MXMetricManagerSubscriber {
    static let shared = Troubles()

    func start() { MXMetricManager.shared.add(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                let why = crash.terminationReason ?? "exception \(crash.exceptionType?.intValue ?? 0), signal \(crash.signal?.intValue ?? 0)"
                Engine.trace("iOS closed build \(crash.metaData.applicationBuildVersion): \(why.prefix(160))")
            }
            for hang in payload.hangDiagnostics ?? [] {
                Engine.trace("Build \(hang.metaData.applicationBuildVersion) froze for \(Int(hang.hangDuration.converted(to: .seconds).value))s")
            }
        }
    }
}
