import AppKit
import SwiftUI

// Read the real asset palette so standalone light/dark previews match the app.
extension Color {
    static let ptAccent = appColor("AccentColor")
    static let ptBrandSky = appColor("PTBrandSky")
    static let ptBackground = appColor("PTBackground")

    private static func appColor(_ name: String) -> Color {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../PTHelper/Assets.xcassets/\(name).colorset/Contents.json")
        guard let data = try? Data(contentsOf: url),
              let asset = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = asset["colors"] as? [[String: Any]],
              let lightEntry = entries.first(where: { $0["appearances"] == nil }) else {
            fatalError("Missing app color asset: \(name)")
        }
        func color(_ entry: [String: Any]) -> NSColor {
            let definition = entry["color"] as! [String: Any]
            let components = definition["components"] as! [String: String]
            return NSColor(srgbRed: Double(components["red"]!)!, green: Double(components["green"]!)!,
                           blue: Double(components["blue"]!)!, alpha: Double(components["alpha"]!)!)
        }
        let light = color(lightEntry)
        let dark = entries.first { entry in
            (entry["appearances"] as? [[String: String]])?.contains { $0["value"] == "dark" } == true
        }.map(color) ?? light
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}
