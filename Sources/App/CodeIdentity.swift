import Foundation
import Security

enum CodeIdentity {
    private static let boundKey = "plyBoundCDHash"
    private static let promptedKey = "plyPromptedCDHash"

    static var cdHash: String {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return "unknown" }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
            return "unknown"
        }
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &info) == errSecSuccess,
              let dict = info as? [String: Any],
              let data = dict[kSecCodeInfoUnique as String] as? Data
        else { return "unknown" }
        return data.map { String(format: "%02x", $0) }.joined()
    }

    static var lastBoundCDHash: String? {
        UserDefaults.standard.string(forKey: boundKey)
    }

    static var buildChangedSinceBind: Bool {
        guard let last = lastBoundCDHash, last != "unknown" else { return false }
        let current = cdHash
        return current != "unknown" && current != last
    }

    static func markBound() {
        let current = cdHash
        guard current != "unknown" else { return }
        UserDefaults.standard.set(current, forKey: boundKey)
    }

    static var shouldPromptRebind: Bool {
        guard buildChangedSinceBind else { return false }
        return UserDefaults.standard.string(forKey: promptedKey) != cdHash
    }

    static func markPrompted() {
        UserDefaults.standard.set(cdHash, forKey: promptedKey)
    }
}
