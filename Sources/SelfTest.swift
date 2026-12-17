import AppKit
import WebKit

// MARK: - Self-test

/// End-to-end check of session isolation: `Twin --selftest <result.json>`.
/// Two throwaway profiles open the same site and write a cookie and a localStorage value with
/// the same name. Each must see only its own value, also from a second window of the same profile.
@MainActor
enum SelfTest {
    private static let site = URL(string: "https://example.com/")!
    private static let probeName = "twin_probe"

    private struct Probe { let cookie: String?; let storage: String?; let raw: String }
    private enum Failure: Error { case timeout(String), notLoaded(String) }

    static func run(writingTo path: String) async -> Bool {
        let profileA = UUID(), profileB = UUID()
        var checks: [[String: Any]] = []
        func record(_ name: String, _ pass: Bool, _ detail: String) {
            checks.append(["check": name, "pass": pass, "detail": detail])
        }

        record("per-profile data stores available", WebSession.isSupported, "dataStoreForIdentifier:")
        if WebSession.isSupported {
            do {
                let windowA = try await open(profileA)
                try await write("A", in: windowA)
                let windowB = try await open(profileB)
                let fresh = try await read(windowB)
                record("B does not see A's cookie or storage", fresh.cookie == nil && fresh.storage == nil, fresh.raw)
                try await write("B", in: windowB)
                let secondWindowA = try await open(profileA)
                let a = try await read(secondWindowA)
                record("A keeps value A in a second window after B wrote B", a.cookie == "A" && a.storage == "A", a.raw)
                let b = try await read(windowB)
                record("B keeps value B", b.cookie == "B" && b.storage == "B", b.raw)
            } catch {
                record("load \(site.absoluteString)", false, String(describing: error))
            }
            await WebSession.destroy(profileA)
            await WebSession.destroy(profileB)
        }

        let pass = checks.allSatisfy { $0["pass"] as? Bool == true }
        let report: [String: Any] = [
            "app": "Twin", "site": site.absoluteString, "pass": pass, "checks": checks,
            "date": ISO8601DateFormatter().string(from: Date()),
        ]
        let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        FileManager.default.createFile(atPath: path, contents: data)
        return pass
    }

    private static func open(_ profileID: UUID) async throws -> WKWebView {
        let webView = WebSession.makeWebView(profileID: profileID)
        webView.load(URLRequest(url: site))
        let deadline = Date().addingTimeInterval(20)
        repeat {
            try await Task.sleep(nanoseconds: 200_000_000)
            if Date() > deadline { throw Failure.timeout(site.absoluteString) }
        } while webView.isLoading
        guard webView.url?.host == site.host else { throw Failure.notLoaded(webView.url?.absoluteString ?? "nil") }
        return webView
    }

    private static func write(_ value: String, in webView: WKWebView) async throws {
        _ = try await evaluate("""
            document.cookie = '\(probeName)=\(value); path=/; max-age=600';
            localStorage.setItem('\(probeName)', '\(value)'); 'ok'
            """, in: webView)
    }

    private static func read(_ webView: WKWebView) async throws -> Probe {
        let raw = try await evaluate(
            "JSON.stringify({cookie: document.cookie, storage: localStorage.getItem('\(probeName)')})", in: webView)
        let json = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] ?? [:]
        let cookie = (json["cookie"] as? String)?
            .split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix(probeName + "=") }
            .map { String($0.dropFirst(probeName.count + 1)) }
        return Probe(cookie: cookie, storage: json["storage"] as? String, raw: raw)
    }

    private static func evaluate(_ script: String, in webView: WKWebView) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(script) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: result as? String ?? "")
                }
            }
        }
    }
}
