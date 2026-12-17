import AppKit

final class UpdateChecker {
    static let shared = UpdateChecker()

    private(set) var availableVersion: String?
    var onChange: (() -> Void)?

    private var timer: Timer?
    private let endpoint = URL(string: "https://api.github.com/repos/oracionlabs/Ply/releases/latest")!

    private init() {}

    func start() {
        check()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 60 * 60, repeats: true) { [weak self] _ in
            self?.check()
        }
    }

    func openDownload() {
        NSWorkspace.shared.open(Brand.siteURL)
    }

    private func check() {
        var request = URLRequest(url: endpoint)
        request.setValue("Ply", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 12
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let self, let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String
            else { return }
            let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
            let newer = Self.isNewer(latest, than: current)
            DispatchQueue.main.async {
                let next = newer ? latest : nil
                guard next != self.availableVersion else { return }
                self.availableVersion = next
                if let next {
                    PlyLog.write("update available \(next)")
                }
                self.onChange?()
            }
        }.resume()
    }

    private static func isNewer(_ latest: String, than current: String) -> Bool {
        let left = latest.split(separator: ".").compactMap { Int($0) }
        let right = current.split(separator: ".").compactMap { Int($0) }
        let count = max(left.count, right.count)
        for index in 0..<count {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b }
        }
        return false
    }
}
