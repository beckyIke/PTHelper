import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers

// Run from the repository root. Uses the unmodified app renderer and joint data.
@main
struct ExportPrototypeAssets {
    @MainActor static func main() throws {
        let output = URL(fileURLWithPath: "docs/prototype/assets/exercises", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for name in ["quad-sets", "straight-leg-raises", "glute-bridges", "heel-raises", "clamshells",
                     "bird-dog", "shoulder-pendulum", "shoulder-rows", "dead-bug"] {
            let source = URL(fileURLWithPath: "PTHelper/Resources/ExerciseAnimations/\(name).json")
            let animation = try JSONDecoder().decode(ExerciseAnimation.self, from: Data(contentsOf: source))
            let figure = ExerciseFigureRenderer(animation: animation)
            func frame(_ position: Int) throws -> CGImage {
                let view = Canvas { context, size in
                    figure.draw(atFrame: Double(position), in: &context, size: size)
                }.frame(width: 360, height: 360 * figure.frame.height / figure.frame.width)
                    .environment(\.colorScheme, .light)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 1
                guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
                return image
            }
            let png = NSBitmapImageRep(cgImage: try frame(animation.stillFrame))
            try png.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
            // Sample the original poses at 10 fps, preserving the original total duration.
            let step = max(1, Int(animation.fps / 10))
            let frames = Array(stride(from: 0, to: animation.frames.count, by: step))
            let target = CGImageDestinationCreateWithURL(output.appendingPathComponent(name + ".gif") as CFURL,
                UTType.gif.identifier as CFString, frames.count, nil)!
            CGImageDestinationSetProperties(target, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            for index in frames {
                CGImageDestinationAddImage(target, try frame(index), [kCGImagePropertyGIFDictionary:
                    [kCGImagePropertyGIFDelayTime: Double(min(step, animation.frames.count - index)) / animation.fps]] as CFDictionary)
            }
            guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
            print("Exported \(animation.name)")
        }
    }
}
