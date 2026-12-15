import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import PTHelper

@MainActor
struct ExerciseAnimationTests {
    private func birdDog() throws -> ExerciseAnimation {
        try #require(ExerciseAnimation.named("Bird Dog"))
    }

    @Test func birdDogIsBundled() throws {
        let animation = try birdDog()
        #expect(animation.name == "Bird Dog")
        #expect(animation.fps == 30)
        #expect(animation.farSide == .right)
        #expect(animation.foregroundArm == nil)
        #expect(animation.duration > 5)
    }

    @Test func everyFrameHasEveryJoint() throws {
        let animation = try birdDog()
        for frame in animation.frames {
            #expect(Set(frame.keys).isSuperset(of: ExerciseAnimation.joints))
        }
    }

    @Test func lookupIgnoresCaseAndSpacing() {
        #expect(ExerciseAnimation.resourceName(for: "Bird Dog") == "bird-dog")
        #expect(ExerciseAnimation.resourceName(for: "  bird   DOG ") == "bird-dog")
        #expect(ExerciseAnimation.resourceName(for: "Around-the-World!") == "around-the-world")
        #expect(ExerciseAnimation.named("bird dog") != nil)
    }

    @Test func missingAnimationIsNil() {
        #expect(ExerciseAnimation.named("Not A Real Exercise") == nil)
    }

    @Test func playbackLoopsAndInterpolates() throws {
        let animation = try birdDog()
        let first = animation.frames[0]["lHand"]!
        let looped = animation.pose(at: animation.duration)["lHand"]!
        #expect(abs(looped.x - first.x) < 1e-9 && abs(looped.y - first.y) < 1e-9)

        // Halfway between two frames lands halfway between their positions.
        let i = animation.frames.count / 3
        let a = animation.frames[i]["rHand"]!, b = animation.frames[i + 1]["rHand"]!
        let mid = animation.pose(at: (Double(i) + 0.5) / animation.fps)["rHand"]!
        #expect(abs(mid.x - (a.x + b.x) / 2) < 1e-9 && abs(mid.y - (a.y + b.y) / 2) < 1e-9)
    }

    @Test func stillPoseIsAnExtendedDiagonal() throws {
        let animation = try birdDog()
        let rest = animation.frames[0], still = animation.stillPose
        // In the still, one hand has reached forward (further left) and one ankle has lifted off the floor.
        let reach = min(still["lHand"]!.x, still["rHand"]!.x) < min(rest["lHand"]!.x, rest["rHand"]!.x) - 0.05
        let lift = max(still["lAnkle"]!.y, still["rAnkle"]!.y) > max(rest["lAnkle"]!.y, rest["rAnkle"]!.y) + 0.05
        #expect(reach && lift)
    }

    // MARK: Whole library

    private func libraryExerciseNames() throws -> [String] {
        let container = try ModelContainer(
            for: Exercise.self, Routine.self, RoutineExercise.self, ScheduledSession.self, ExerciseLog.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        SeedData.seedIfNeeded(context: container.mainContext)
        return try container.mainContext.fetch(FetchDescriptor<Exercise>()).map(\.name)
    }

    @Test func everyLibraryExerciseHasAnAnimation() throws {
        let names = try libraryExerciseNames()
        #expect(names.count == 41)
        let missing = names.filter { ExerciseAnimation.named($0) == nil }
        #expect(missing.isEmpty, "No animation for: \(missing)")
    }

    @Test func everyLibraryExerciseHasACompactIconFromItsAnimation() throws {
        for name in try libraryExerciseNames() {
            let icon = try #require(ExerciseAnimation.icon(named: name))
            let animation = try #require(ExerciseAnimation.named(name))
            #expect(icon.frames.count == 1, "\(name) must not load a full animation for a row icon")
            #expect(animation.frames.contains(icon.frames[0]), "\(name) icon is stale")
            #expect(icon.name == name)
            #expect(icon.focus.isEmpty) // Full-body context is more legible in a small row icon.
            #expect(icon.farSide == animation.farSide)
            #expect(icon.foregroundArm == animation.foregroundArm)
            #expect(icon.foregroundLeg == animation.foregroundLeg)
            #expect(icon.showsFeet == animation.showsFeet)
            #expect(icon.trails.isEmpty && icon.glows.isEmpty && icon.cues.isEmpty)
            #expect(icon.bounds.width > 0 && icon.bounds.height > 0)
        }
    }

    @Test func iconLookupSupportsFallbackAndNormalizedNames() {
        #expect(ExerciseAnimation.icon(named: "My Custom Exercise") == nil)
        #expect(ExerciseAnimation.icon(named: "  bird   DOG ")?.name == "Bird Dog")
    }

    @Test func libraryAnimationsAreCompleteAndLoopSeamlessly() throws {
        for name in try libraryExerciseNames() {
            let animation = try #require(ExerciseAnimation.named(name))
            #expect(animation.name == name)
            let maximumDuration: Double = 20
            #expect(animation.duration > 2 && animation.duration < maximumDuration, "\(name) is \(animation.duration)s")
            for frame in animation.frames {
                #expect(Set(frame.keys).isSuperset(of: ExerciseAnimation.joints), "\(name) is missing joints")
            }
            // Last frame flows back into the first without a visible jump.
            let first = animation.frames[0], last = animation.frames[animation.frames.count - 1]
            let jump = ExerciseAnimation.joints.map { hypot(first[$0]!.x - last[$0]!.x, first[$0]!.y - last[$0]!.y) }.max()!
            #expect(jump < 0.02, "\(name) jumps \(jump) at the loop seam")
            // Close-ups and glows only reference joints that exist.
            for joint in animation.focus + animation.glows.flatMap(\.joints) {
                #expect(first[joint] != nil, "\(name) references unknown joint \(joint)")
            }
            for glow in animation.glows {
                #expect(glow.intensity.count == animation.frames.count)
            }
        }
    }

    @Test func libraryUsesFitnessStyleAndValidCues() throws {
        for name in try libraryExerciseNames() {
            let animation = try #require(ExerciseAnimation.named(name))
            #expect(animation.figureStyle == .fitness, "\(name) uses the old figure")
            #expect(animation.cues.first?.startFrame == 0)
            var previous = -1
            for cue in animation.cues {
                #expect(cue.startFrame > previous && cue.startFrame < animation.frames.count)
                #expect(!cue.label.isEmpty)
                #expect(animation.cue(atFrame: Double(cue.startFrame)) == cue.label)
                previous = cue.startFrame
            }
            #expect(animation.bounds.width > 0 && animation.bounds.height > 0)
            for frame in animation.frames {
                #expect(frame.values.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            }
        }
    }

    @Test func ankleAlphabetDemonstratesABCWithAStationaryLeg() throws {
        let animation = try #require(ExerciseAnimation.named("Ankle Alphabet"))
        let labels = Set(animation.cues.map(\.label))
        for letter in "ABC" {
            #expect(labels.contains("Trace \(letter) with your toe"))
        }
        #expect(!labels.contains("Trace D with your toe"))
        #expect(animation.trails.count == 3)
        var previousEnd = -1
        for trail in animation.trails {
            #expect(trail.resetOnCue == true)
            #expect(trail.color == .secondary)
            #expect(trail.fades == false)
            let drawing = try #require(trail.drawing)
            #expect(drawing.startFrame > previousEnd)
            #expect(drawing.endFrame <= animation.frames.count)
            #expect(drawing.points.count < trail.frames)
            #expect(drawing.points.allSatisfy { $0.count == 2 && $0.allSatisfy { $0.isFinite && abs($0) <= 1 } })
            #expect(drawing.path(atFrame: Double(drawing.startFrame) - 0.1).isEmpty)
            #expect(drawing.path(atFrame: Double(drawing.endFrame)).isEmpty)
            let hold = drawing.points.suffix(Int(animation.fps))
            #expect(hold.allSatisfy { $0 == drawing.points.last })
            previousEnd = drawing.endFrame
        }
        let first = animation.frames[0]
        for frame in animation.frames {
            for joint in ["lHip", "lKnee", "lAnkle", "rAnkle"] {
                #expect(frame[joint] == first[joint], "Alphabet moved \(joint) instead of only the ankle")
            }
        }
    }

    @Test func letterDrawingBuildsProgressivelyAndResetsBetweenLetters() {
        let drawing = ExerciseAnimation.Trail.Drawing(startFrame: 10, points: [[-1, -1], [0, 1], [1, -1]])
        #expect(drawing.path(atFrame: 9.5).isEmpty)
        #expect(drawing.path(atFrame: 11.5) == [CGPoint(x: -1, y: -1), CGPoint(x: 0, y: 1), CGPoint(x: 0.5, y: 0)])
        #expect(drawing.path(atFrame: 12.75) == [CGPoint(x: -1, y: -1), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: -1)])
        #expect(drawing.path(atFrame: 13).isEmpty)
    }

    @Test func balanceDiagonalReachesAcrossTowardRaisedFoot() throws {
        let animation = try #require(ExerciseAnimation.named("Single Leg Balance with Arm Reach"))
        #expect(animation.foregroundArm == .left)
        #expect(animation.farSide == .left) // Keep the reaching arm's lighter shade.
        let cue = try #require(animation.cues.firstIndex { $0.label == "Reach across toward raised foot" })
        let end = try #require(animation.cues.dropFirst(cue + 1).first?.startFrame)
        let reach = animation.frames[end - 1], rest = animation.frames[0]
        let hand = try #require(reach["lHand"])
        let root = try #require(reach["root"])
        let shoulder = try #require(reach["lShoulder"])
        let elbow = try #require(reach["lElbow"])
        let armLength = hypot(shoulder.x - elbow.x, shoulder.y - elbow.y)
            + hypot(elbow.x - hand.x, elbow.y - hand.y)
        // Keep a meaningful downward, cross-body reach at any authored body proportion.
        #expect(hand.x < root.x - armLength * 0.2)
        #expect(hand.y < shoulder.y - armLength * 0.6)
        #expect(reach["rAnkle"]!.y > rest["rAnkle"]!.y + 0.05)
        #expect(reach["lAnkle"] == rest["lAnkle"])
    }

    @Test func feetAreVisibleOnlyForFootExercises() throws {
        let namesWithFeet: Set<String> = ["Ankle Alphabet", "Heel Raises", "Towel Scrunches", "Ankle Eversion with Band"]
        for name in try libraryExerciseNames() {
            let animation = try #require(ExerciseAnimation.named(name))
            #expect(animation.showsFeet == namesWithFeet.contains(name), "Unexpected feet visibility for \(name)")
            if animation.showsFeet {
                for frame in animation.frames {
                    for side in ["l", "r"] {
                        for joint in ["Heel", "Ball", "Toe"] {
                            #expect(frame[side + joint] != nil)
                        }
                    }
                }
            }
        }
    }

    @Test func chestStretchesAndTowelKeepTheirLayering() throws {
        for name in ["Thoracic Rotation", "Shoulder Cross-Body Stretch"] {
            let animation = try #require(ExerciseAnimation.named(name))
            #expect(animation.armsInFront)
            #expect(animation.foregroundArm == nil) // The far arm stays beneath the near arm.
        }
        let quads = try #require(ExerciseAnimation.named("Short Arc Quads"))
        #expect(quads.props.contains { $0.style == .towel && $0.layer == .betweenLegs })
    }

    @Test func olderAnimationsKeepDefaultVisibilityAndLayering() throws {
        let json = #"{"name":"Legacy","fps":30,"frames":[]}"#.data(using: .utf8)!
        let animation = try JSONDecoder().decode(ExerciseAnimation.self, from: json)
        #expect(!animation.showsFeet)
        #expect(!animation.armsInFront)
        #expect(animation.foregroundArm == nil)
    }

    @Test func bandRotationsIncludeSubtleHandTrails() throws {
        for name in ["External Rotation with Band", "Internal Rotation with Band"] {
            let animation = try #require(ExerciseAnimation.named(name))
            let trail = try #require(animation.trails.first)
            #expect(trail.joint == "lHand")
            #expect(trail.resetOnCue == true)
            #expect(trail.color == nil && trail.fades == nil && trail.drawing == nil)
            let opacity = try #require(trail.opacity)
            #expect(opacity < 0.4)
            #expect(trail.frames <= Int(animation.fps))
            #expect(animation.focus.contains("lHand"))
            #expect(animation.props.contains { $0.type == .circle && $0.style == .prop })
            let band = try #require(animation.props.first { $0.style == .band })
            #expect(band.layer == .foreground)
            let first = animation.frames[0]
            for frame in animation.frames {
                for joint in ["root", "chest", "lShoulder", "lElbow"] {
                    #expect(frame[joint] == first[joint])
                }
            }
        }
    }

    @Test func piriformisShowsSetupBeforePullAndKeepsCrossedLegVisible() throws {
        let animation = try #require(ExerciseAnimation.named("Piriformis Stretch"))
        #expect(animation.foregroundLeg == .right)
        let labels = animation.cues.map(\.label)
        let open = try #require(labels.firstIndex(of: "Open your right knee outward"))
        let cross = try #require(labels.firstIndex(of: "Right ankle over left knee"))
        let pull = try #require(labels.firstIndex(of: "Pull gently toward your chest"))
        #expect(open < cross && cross < pull)
        let first = animation.frames[0]
        for frame in animation.frames {
            for joint in ["root", "chest", "head"] {
                #expect(frame[joint] == first[joint])
            }
        }
        let other = try birdDog()
        #expect(other.foregroundLeg == nil)
    }

    @Test func headRotationKeepsFaceDirectionCues() throws {
        for name in ["Cervical Range of Motion", "Thoracic Rotation"] {
            let animation = try #require(ExerciseAnimation.named(name))
            #expect(animation.showsFace)
            #expect(animation.frames.allSatisfy { $0["nose"] != nil })
            for frame in animation.frames {
                let left = try #require(frame["lEye"]), right = try #require(frame["rEye"])
                #expect(left != right)
            }
        }
    }
}
