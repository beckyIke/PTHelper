import AVFoundation
import Vision
import Foundation

actor VideoPoseGenerator {
    static let shared = VideoPoseGenerator()
    static let maximumDuration: Double = 20

    func duration(of source: URL) async throws -> Double {
        let value = try await AVURLAsset(url: source).load(.duration).seconds
        guard value.isFinite, value >= 1 else { throw PoseAnimationBuilder.GenerationError.invalidRange }
        return value
    }

    func generate(source: URL, start: Double, end: Double, name: String,
                  progress: @Sendable @escaping (Double) async -> Void) async throws -> GeneratedAnimationPayload {
        try Task.checkCancellation()
        let duration = try await duration(of: source)
        guard start.isFinite, end.isFinite, start >= 0, end <= duration + 0.01,
              end - start >= 1, end - start <= Self.maximumDuration else {
            throw PoseAnimationBuilder.GenerationError.invalidRange
        }
        let asset = AVURLAsset(url: source)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 960, height: 960)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1 / 60, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1 / 60, preferredTimescale: 600)
        defer { generator.cancelAllCGImageGeneration() }
        let fps = 15.0, count = Int(floor((end - start) * fps))
        var samples: [DetectedExercisePose] = []
        var aspect = 1.0
        for index in 0..<count {
            try Task.checkCancellation()
            let time = start + Double(index) / fps
            let result = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600))
            try Task.checkCancellation()
            let image = result.image
            aspect = Double(image.width) / Double(image.height)
            let sample = try autoreleasepool {
                try Self.detect(image: image, time: Double(index) / fps)
            }
            if sample.personCount > 1 { throw PoseAnimationBuilder.GenerationError.multiplePeople }
            samples.append(sample)
            await progress(Double(index + 1) / Double(count))
        }
        try Task.checkCancellation()
        return try PoseAnimationBuilder.build(samples: samples, aspectRatio: aspect, name: name)
    }

    private static func detect(image: CGImage, time: Double) throws -> DetectedExercisePose {
        let request = VNDetectHumanBodyPoseRequest()
        do {
            try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
        } catch {
            throw PoseAnimationBuilder.GenerationError.processingUnavailable
        }
        let people = request.results ?? []
        guard people.count == 1, let observation = people.first else {
            return DetectedExercisePose(time: time, personCount: people.count, joints: [:])
        }
        let points = try observation.recognizedPoints(.all)
        let mapping: [String: VNHumanBodyPoseObservation.JointName] = [
            "root": .root, "neck": .neck, "head": .nose,
            "lShoulder": .leftShoulder, "rShoulder": .rightShoulder,
            "lElbow": .leftElbow, "rElbow": .rightElbow, "lHand": .leftWrist, "rHand": .rightWrist,
            "lHip": .leftHip, "rHip": .rightHip, "lKnee": .leftKnee, "rKnee": .rightKnee,
            "lAnkle": .leftAnkle, "rAnkle": .rightAnkle
        ]
        var joints: [String: DetectedExercisePose.Point] = [:]
        for (name, joint) in mapping {
            if let point = points[joint] {
                joints[name] = .init(x: point.location.x, y: point.location.y, confidence: Double(point.confidence))
            }
        }
        // A side/rear view may hide the nose. Use an observed ear, without fabricating an unseen limb.
        if (joints["head"]?.confidence ?? 0) < 0.3 {
            let ears = [points[.leftEar], points[.rightEar]].compactMap { $0 }.filter { $0.confidence >= 0.3 }
            if let ear = ears.max(by: { $0.confidence < $1.confidence }) {
                joints["head"] = .init(x: ear.location.x, y: ear.location.y, confidence: Double(ear.confidence))
            }
        }
        return DetectedExercisePose(time: time, personCount: 1, joints: joints)
    }
}
