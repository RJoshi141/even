import Foundation

/// API keys from Secrets.plist, which is gitignored (template: ios/Secrets.example.plist).
/// Missing file or key: the features that need it stay off.
enum Secrets {
    private static let values: [String: String] = {
        guard let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
        else { return [:] }
        return dict
    }()

    /// 511.org open data token, for live Muni arrivals and alerts.
    static var key511: String? {
        guard let k = values["Key511"], !k.isEmpty, !k.contains(" ") else { return nil }
        return k
    }
}
