import SwiftUI

/// Draws one frame of an `ExerciseAnimation`: props, muscle glows, trails, then the activity figure.
/// Shared by `ExerciseFigureView` and the Mac preview tool in `tools/stick-figure/`, so previews match the app.
struct ExerciseFigureRenderer {
    let animation: ExerciseAnimation
    var isIcon = false
    var cuePosition: Double? = nil
    var near: Color = .ptAccent
    var far: Color = .ptBrandSky
    var propColor: Color = .primary.opacity(0.14)
    var bandColor: Color = .ptAccent
    var glowColor: Color = .ptBrandSky

    /// Stroke sizes in animation units.
    static let limbWidth = 0.062
    static let torsoWidth = 0.12
    static let headRadius = 0.058
    static let fitnessArmWidth: CGFloat = 0.046
    static let fitnessLegWidth: CGFloat = 0.050
    static let fitnessJointRounding: CGFloat = 0.012
    /// Keep every exercise figure comfortably inside its stage while preserving its proportions.
    static let figureScale: CGFloat = 0.75
    /// Room around the scene bounds for limb thickness and the head.
    static let margin = 0.09

    // Use the same adaptive palette as the rest of the app, including dark mode.
    static let fitnessTint: Color = .ptAccent
    static let fitnessBackground: Color = .ptBackground

    var frame: CGRect {
        if isIcon {
            return animation.bounds.insetBy(dx: -0.065, dy: -0.065)
        }
        var bounds = animation.bounds.insetBy(dx: -Self.margin, dy: -Self.margin)
        if animation.figureStyle == .fitness {
            let width = max(bounds.width, 0.58)
            bounds.origin.x -= (width - bounds.width) / 2
            bounds.size.width = width
            if !animation.cues.isEmpty {
                bounds.origin.y -= 0.14
                bounds.size.height += 0.14
            }
        }
        return bounds
    }

    func draw(atFrame position: Double, in canvas: inout GraphicsContext, size: CGSize) {
        let pose = animation.pose(atFrame: position)
        let frame = self.frame
        let scale = isIcon
            ? min(size.width / frame.width, size.height / frame.height) * 0.9
            : size.width / frame.width * Self.figureScale   // points per animation unit
        let hasDrawing = !isIcon && animation.trails.contains { $0.drawing != nil }
        let offset = CGPoint(
            x: (size.width - frame.width * scale) / 2 + (hasDrawing ? size.width * 0.14 : 0),
            y: (size.height - frame.height * scale) / 2
        )
        func map(_ v: CGPoint) -> CGPoint {
            CGPoint(
                x: offset.x + (v.x - frame.minX) * scale,
                y: offset.y + (frame.maxY - v.y) * scale
            )
        }
        func p(_ key: String) -> CGPoint? { pose[key].map(map) }
        let fitness = animation.figureStyle == .fitness
        let limb = (fitness ? Self.fitnessArmWidth : CGFloat(Self.limbWidth)) * scale

        if fitness {
            canvas.clip(to: Path(CGRect(origin: .zero, size: size)))
            canvas.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Self.fitnessBackground))
        }

        func stroke(_ points: [CGPoint], _ color: Color, _ width: CGFloat) {
            guard let first = points.first else { return }
            var path = Path()
            path.move(to: first)
            points.dropFirst().forEach { path.addLine(to: $0) }
            canvas.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        func stroke(_ keys: [String], _ color: Color, _ width: CGFloat) {
            stroke(keys.compactMap(p), color, width)
        }

        func drawProp(_ prop: ExerciseAnimation.Prop, in context: inout GraphicsContext) {
            let color: Color = switch prop.style ?? .prop {
            case .band: bandColor
            case .strap: .primary.opacity(0.45)
            case .towel: .primary.opacity(0.22)
            case .prop: propColor
            }
            switch prop.type {
            case .line:
                let points = (prop.points ?? []).compactMap { $0.resolve(in: pose) }.map(map)
                var path = Path()
                if let first = points.first {
                    path.move(to: first)
                    points.dropFirst().forEach { path.addLine(to: $0) }
                }
                let width = (prop.width ?? 0.02) * scale
                if prop.layer == .foreground {
                    // Keep the band distinct where it crosses a figure of the same color.
                    context.stroke(path, with: .color(Self.fitnessBackground), style: StrokeStyle(
                        lineWidth: width + 0.006 * scale, lineCap: .round, lineJoin: .round))
                }
                context.stroke(path, with: .color(color), style: StrokeStyle(
                    lineWidth: width, lineCap: .round, lineJoin: .round))
            case .circle:
                if let c = prop.center?.resolve(in: pose), let r = prop.radius {
                    let center = map(c), radius = r * scale
                    let circle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                       width: radius * 2, height: radius * 2))
                    if prop.layer == .betweenLegs {
                        // The towel occludes the far leg instead of tinting it through a translucent fill.
                        context.fill(circle, with: .color(Self.fitnessBackground))
                    }
                    context.fill(circle, with: .color(color))
                }
            case .rect:
                if let r = prop.rect, r.count == 4 {
                    let topLeft = map(CGPoint(x: r[0], y: r[1] + r[3]))
                    let rect = CGRect(x: topLeft.x, y: topLeft.y, width: r[2] * scale, height: r[3] * scale)
                    context.fill(Path(roundedRect: rect, cornerRadius: (prop.corner ?? 0.015) * scale), with: .color(color))
                }
            }
        }

        for prop in animation.props where (prop.layer ?? .background) == .background {
            drawProp(prop, in: &canvas)
        }
        func drawBetweenLegs(_ context: inout GraphicsContext) {
            for prop in animation.props where prop.layer == .betweenLegs {
                drawProp(prop, in: &context)
            }
        }

        func drawForegroundProps(_ context: inout GraphicsContext) {
            for prop in animation.props where prop.layer == .foreground {
                drawProp(prop, in: &context)
            }
        }

        // Include foot contact points only when the exercise displays feet.
        let footJoints = animation.showsFeet ? ["lHeel", "rHeel", "lBall", "rBall", "lToe", "rToe"] : []
        let points = (ExerciseAnimation.joints + footJoints).compactMap(p)
        if let groundY = points.map(\.y).max() {
            let grounded = points.filter { $0.y > groundY - limb * 1.5 }
            let minX = grounded.map(\.x).min() ?? 0, maxX = grounded.map(\.x).max() ?? 0
            let width = max(maxX - minX + limb * 2, 0.28 * scale)
            let shadow = CGRect(x: (minX + maxX) / 2 - width / 2, y: groundY + limb * 0.6 - 0.012 * scale,
                                width: width, height: 0.024 * scale)
            canvas.fill(Path(ellipseIn: shadow), with: .color(fitness ? Self.fitnessTint.opacity(0.07) : .primary.opacity(0.08)))
        }

        // Trails retain complete drawings when requested; motion trails otherwise fade.
        for trail in animation.trails {
            var count = min(trail.frames, animation.frames.count - 1)
            if let drawing = trail.drawing {
                guard position >= Double(drawing.startFrame), position < Double(drawing.endFrame) else { continue }
                count = min(count, Int(position) - drawing.startFrame)
                if !isIcon {
                    // Enlarge the tracing plane beside the foot so shortened feet still teach a readable letter.
                    let side = min(size.width * 0.25, size.height * 0.40)
                    let center = CGPoint(x: size.width * 0.21, y: size.height * 0.42)
                    let path = drawing.path(atFrame: position).map {
                        CGPoint(x: center.x + $0.x * side / 2, y: center.y - $0.y * side / 2)
                    }
                    let color = trail.color == .secondary ? far : bandColor
                    stroke(path, color, max(1.5, size.width * 0.012))
                }
            }
            if trail.resetOnCue == true, let cue = animation.cues.last(where: { Double($0.startFrame) <= position }) {
                count = min(count, max(0, Int(position) - cue.startFrame))
            }
            guard count > 1 else { continue }
            let path = (0...count).map { step -> CGPoint? in
                let back = position - Double(count - step)
                let wrapped = back < 0 ? back + Double(animation.frames.count) : back
                return animation.pose(atFrame: wrapped)[trail.joint].map(map)
            }.compactMap { $0 }
            for i in 1..<path.count {
                let alpha = trail.fades == false ? 1 : Double(i) / Double(path.count)
                let color = trail.color == .secondary ? far : bandColor
                stroke([path[i - 1], path[i]], color.opacity(alpha * min(1, max(0, trail.opacity ?? 0.9))), limb * 0.45)
            }
        }

        // Muscle glows, under the limbs
        for glow in animation.glows {
            let amount = animation.intensity(of: glow, atFrame: position)
            guard amount > 0.01 else { continue }
            var glowCanvas = canvas
            glowCanvas.addFilter(.blur(radius: limb * 0.5))
            let pts = glow.joints.compactMap(p)
            let color = fitness ? Self.fitnessTint.opacity(0.4 * amount) : glowColor.opacity(0.75 * amount)
            if pts.count == 1, let c = pts.first {
                let r = limb * 1.6
                glowCanvas.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color))
            } else if let first = pts.first {
                var path = Path()
                path.move(to: first)
                pts.dropFirst().forEach { path.addLine(to: $0) }
                glowCanvas.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: limb * 2.4, lineCap: .round, lineJoin: .round))
            }
        }

        if fitness {
            drawFitness(pose, atFrame: position, in: &canvas, size: size, scale: scale, map: map, drawBetweenLegs: drawBetweenLegs,
                        drawForegroundProps: drawForegroundProps)
            return
        }

        // Figure: far limbs first and lighter, then the torso, then near limbs on top.
        let f = animation.farSide.rawValue, n = animation.farSide.opposite.rawValue
        stroke(["\(f)Hip", "\(f)Knee", "\(f)Ankle"], far, limb)
        stroke(["\(f)Shoulder", "\(f)Elbow", "\(f)Hand"], far, limb)
        if animation.showsFeet {
            stroke(["\(f)Ankle", "\(f)Heel", "\(f)Ball", "\(f)Toe"], far, limb * 0.6)
        }
        drawBetweenLegs(&canvas)

        if let lHip = p("lHip"), let rHip = p("rHip"), let lSh = p("lShoulder"), let rSh = p("rShoulder") {
            stroke([midpoint(lHip, rHip), midpoint(lSh, rSh)], near, Self.torsoWidth * scale)
            if distance(lSh, rSh) > limb {   // front view only; shoulders overlap side-on
                stroke([lSh, rSh], near, limb * 1.4)
            }
        }

        // Near limbs are a touch deeper than the torso so they still read where they cross it.
        let limbColor = near.mix(with: .black, by: 0.16)
        stroke(["\(n)Hip", "\(n)Knee", "\(n)Ankle"], limbColor, limb)
        stroke(["\(n)Shoulder", "\(n)Elbow", "\(n)Hand"], limbColor, limb)
        if animation.showsFeet {
            stroke(["\(n)Ankle", "\(n)Heel", "\(n)Ball", "\(n)Toe"], limbColor, limb * 0.6)
        }

        // Head just beyond the neck, along the neck → head direction.
        if let neck = p("neck"), let head = p("head") {
            let d = max(distance(neck, head), 1)
            let radius = Self.headRadius * scale
            let reach = max(radius * 1.45, d * 0.9)
            let center = CGPoint(x: neck.x + (head.x - neck.x) / d * reach, y: neck.y + (head.y - neck.y) / d * reach)
            canvas.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                        with: .color(near))
            // Nose: shows which way the head faces (neck exercises only).
            if animation.showsFace, let nose = p("nose") {
                // The nose bone is 0.05 units long; its projected length says how far the face is turned.
                let offset = CGPoint(x: nose.x - head.x, y: nose.y - head.y)
                let length = hypot(offset.x, offset.y)
                let spread = min(length / (0.05 * scale), 1)
                let dir = length > 0.5 ? CGPoint(x: offset.x / length, y: offset.y / length) : .zero
                let noseCenter = CGPoint(x: center.x + dir.x * radius * 0.95 * spread, y: center.y + dir.y * radius * 0.95 * spread)
                let r = radius * 0.32
                canvas.fill(Path(ellipseIn: CGRect(x: noseCenter.x - r, y: noseCenter.y - r, width: r * 2, height: r * 2)),
                            with: .color(far))
            }
        }
        drawForegroundProps(&canvas)
    }

    /// A compact activity glyph with a tapered torso, rounded limbs and quiet joint cues.
    private func drawFitness(_ pose: ExerciseAnimation.Pose, atFrame position: Double,
                             in canvas: inout GraphicsContext, size: CGSize, scale: CGFloat,
                             map: (CGPoint) -> CGPoint,
                             drawBetweenLegs: (inout GraphicsContext) -> Void,
                             drawForegroundProps: (inout GraphicsContext) -> Void) {
        func p(_ key: String) -> CGPoint? { pose[key].map(map) }
        func path(_ keys: [String]) -> Path {
            let points = keys.compactMap(p)
            return Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                guard points.count > 1 else { return }
                for i in 1..<(points.count - 1) {
                    let previous = points[i - 1], bend = points[i], next = points[i + 1]
                    let incoming = distance(previous, bend), outgoing = distance(bend, next)
                    guard incoming > 0.001, outgoing > 0.001 else {
                        path.addLine(to: bend)
                        continue
                    }
                    // Soften only the corner, keeping the rest of each limb straight and
                    // the joint marker within the stroke. Clamp for foreshortened limbs.
                    let trim = min(Self.fitnessJointRounding * scale, min(incoming, outgoing) * 0.15)
                    let entry = CGPoint(x: bend.x + (previous.x - bend.x) * trim / incoming,
                                        y: bend.y + (previous.y - bend.y) * trim / incoming)
                    let exit = CGPoint(x: bend.x + (next.x - bend.x) * trim / outgoing,
                                       y: bend.y + (next.y - bend.y) * trim / outgoing)
                    path.addLine(to: entry)
                    path.addQuadCurve(to: exit, control: bend)
                }
                path.addLine(to: points[points.count - 1])
            }
        }
        func stroke(_ keys: [String], color: Color, width: CGFloat) {
            canvas.stroke(path(keys), with: .color(color),
                          style: StrokeStyle(lineWidth: width * scale, lineCap: .round, lineJoin: .round))
        }
        func joint(_ key: String, color: Color, radius: CGFloat = 0.0065) {
            guard let center = p(key) else { return }
            let r = radius * scale
            let dot = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            canvas.fill(dot, with: .color(color.mix(with: Self.fitnessBackground, by: 0.18)))
        }
        func leg(_ side: String, color: Color, foreground: Bool = false) {
            // Most figures end at the ankle; foot exercises retain the moving foot and toes.
            let keys = ["\(side)Hip", "\(side)Knee", "\(side)Ankle"]
            if foreground {
                stroke(keys, color: Self.fitnessBackground, width: Self.fitnessLegWidth + 0.008)
            }
            stroke(keys, color: color, width: Self.fitnessLegWidth)
            joint("\(side)Knee", color: color)
            joint("\(side)Ankle", color: color, radius: 0.005)
            if animation.showsFeet {
                stroke(["\(side)Ankle", "\(side)Heel", "\(side)Ball", "\(side)Toe"],
                       color: color, width: 0.030)
                joint("\(side)Ball", color: color, radius: 0.004)
            }
        }
        func arm(_ side: String, color: Color, foreground: Bool) {
            let keys = ["\(side)Shoulder", "\(side)Elbow", "\(side)Hand"]
            if foreground {
                // A fine gap keeps the moving arm readable when it passes across the torso.
                stroke(keys, color: Self.fitnessBackground, width: Self.fitnessArmWidth + 0.008)
            }
            stroke(keys, color: color, width: Self.fitnessArmWidth)
            joint("\(side)Shoulder", color: color, radius: 0.008)
            joint("\(side)Elbow", color: color)
        }

        let foreground = near
        let background = far
        let f = animation.farSide.rawValue, n = animation.farSide.opposite.rawValue
        let farArmInFront = animation.foregroundArm == animation.farSide
        if animation.foregroundLeg?.rawValue != f { leg(f, color: background) }
        if !farArmInFront && !animation.armsInFront {
            arm(f, color: background, foreground: false)
        }
        drawBetweenLegs(&canvas)
        if animation.foregroundLeg?.rawValue != n { leg(n, color: foreground) }

        if let lHip = p("lHip"), let rHip = p("rHip"), let lSh = p("lShoulder"), let rSh = p("rShoulder") {
            let top = midpoint(lSh, rSh), bottom = midpoint(lHip, rHip)
            let lumbar = p("lumbar"), chest = p("chest")
            let lumbarOffset = if let lumbar, let chest {
                CGPoint(x: lumbar.x - (bottom.x * 0.65 + chest.x * 0.35),
                        y: lumbar.y - (bottom.y * 0.65 + chest.y * 0.35))
            } else { CGPoint.zero }
            let length = max(distance(top, bottom), 1)
            let axis = CGPoint(x: (bottom.x - top.x) / length, y: (bottom.y - top.y) / length)
            let normal = CGPoint(x: -axis.y, y: axis.x)
            func offset(_ point: CGPoint, across: CGFloat, along: CGFloat = 0) -> CGPoint {
                CGPoint(x: point.x + normal.x * across + axis.x * along,
                        y: point.y + normal.y * across + axis.y * along)
            }
            func lowerCurve(_ point: CGPoint) -> CGPoint {
                let control = offset(point, across: 0, along: -length * 0.25)
                return CGPoint(x: control.x + lumbarOffset.x * 2, y: control.y + lumbarOffset.y * 2)
            }
            let shoulderWidth = max(distance(lSh, rSh) * 0.5 + 0.003 * scale, 0.041 * scale)
            let hipWidth = max(distance(lHip, rHip) * 0.5 + 0.003 * scale, 0.029 * scale)
            let topA = offset(top, across: shoulderWidth), topB = offset(top, across: -shoulderWidth)
            let bottomA = offset(bottom, across: hipWidth), bottomB = offset(bottom, across: -hipWidth)
            let torso = Path { path in
                path.move(to: topA)
                path.addQuadCurve(to: topB, control: offset(top, across: 0, along: -shoulderWidth * 0.85))
                path.addCurve(to: bottomB, control1: offset(topB, across: 0, along: length * 0.45),
                              control2: lowerCurve(bottomB))
                path.addQuadCurve(to: bottomA, control: offset(bottom, across: 0, along: 0.027 * scale))
                path.addCurve(to: topA, control1: lowerCurve(bottomA),
                              control2: offset(topA, across: 0, along: length * 0.45))
                path.closeSubpath()
            }
            canvas.fill(torso, with: .color(foreground))
            joint("\(n)Hip", color: foreground, radius: 0.006)
        }
        if animation.armsInFront && !farArmInFront {
            arm(f, color: background, foreground: true)
        }
        arm(n, color: foreground, foreground: true)
        if farArmInFront {
            arm(f, color: background, foreground: true)
        }

        if let side = animation.foregroundLeg {
            leg(side.rawValue, color: side == animation.farSide ? background : foreground, foreground: true)
        }

        if let head = p("head"), let neck = p("neck") {
            let radius = 0.047 * scale
            let d = max(distance(neck, head), 1)
            let center = CGPoint(x: head.x - (head.x - neck.x) / d * 0.008 * scale,
                                 y: head.y - (head.y - neck.y) / d * 0.008 * scale)
            canvas.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                              width: radius * 2, height: radius * 2)), with: .color(foreground))
            if animation.showsFace, let nose = p("nose") {
                // Two eye markers follow the head's orientation. Keep a small separation
                // at profile angles so the direction cue never collapses to a single dot.
                let facing = CGPoint(x: nose.x - head.x, y: nose.y - head.y)
                let eyeMid = CGPoint(x: center.x + facing.x * 0.55,
                                     y: center.y + facing.y * 0.55)
                let left = p("lEye"), right = p("rEye")
                let eyeAxis = if let left, let right {
                    CGPoint(x: left.x - right.x, y: left.y - right.y)
                } else { CGPoint(x: radius, y: 0) }
                let separation = max(hypot(eyeAxis.x, eyeAxis.y), 0.001)
                let halfSpread = max(radius * 0.24, min(radius * 0.38, separation * 0.38))
                let dotRadius = radius * 0.16
                for sign: CGFloat in [-1, 1] {
                    let eye = CGPoint(x: eyeMid.x + sign * eyeAxis.x / separation * halfSpread,
                                      y: eyeMid.y + sign * eyeAxis.y / separation * halfSpread)
                    canvas.fill(Path(ellipseIn: CGRect(x: eye.x - dotRadius, y: eye.y - dotRadius,
                                                      width: dotRadius * 2, height: dotRadius * 2)),
                                with: .color(foreground.mix(with: Self.fitnessBackground, by: 0.60)))
                }
            }
        }

        drawForegroundProps(&canvas)

        if !isIcon, let cue = animation.cue(atFrame: self.cuePosition ?? position) {
            let captionScale = scale / Self.figureScale
            // Crop the figure above this band, including legs outside an upper-body close-up.
            canvas.fill(Path(CGRect(x: 0, y: size.height - 0.14 * captionScale,
                                    width: size.width, height: 0.14 * captionScale)), with: .color(Self.fitnessBackground))
            let text = Text(cue).font(.system(size: min(15, max(9, 0.031 * captionScale)), weight: .medium))
                .foregroundColor(.secondary)
            // Constrain captions so narrow portrait and close-up stages don't clip longer cues.
            let rect = CGRect(x: 8, y: size.height - 0.13 * captionScale,
                              width: max(0, size.width - 16), height: 0.12 * captionScale)
            canvas.draw(text, in: rect)
        }
    }

    private func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}
