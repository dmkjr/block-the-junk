import Foundation

/// Numbers read from a shared screenshot, waiting for the user to confirm them in the main app.
///
/// The Share extension runs in its own process and can only show a plain alert, so it OCRs the
/// image and parks the candidate numbers here. The next time the app opens it picks them up and
/// presents the review screen. Only the numbers travel — the image itself never leaves the
/// extension's temporary file.
enum ScreenshotImport {
    static let key = "screenshotImport.pending"

    private static let backing = SharedStorage.backing

    static func pending(numbers: [String]) {
        let cleaned = numbers
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { clear(); return }
        backing.set(try? JSONEncoder.iso.encode(cleaned), for: key)
    }

    static func take() -> [String]? {
        guard let data = backing.data(for: key) else { return nil }
        clear()
        return (try? JSONDecoder.iso.decode([String].self, from: data))?.filter { !$0.isEmpty }
    }

    static func clear() {
        backing.set(nil, for: key)
    }
}