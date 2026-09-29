"""Description-level checks in 3D, before camera projection can hide a movement error.

Run: python3 -B -m unittest discover -s tools/stick-figure/author -p 'test_*.py'
"""
import math
from pathlib import Path
import re
import unittest

from alphabet import LETTERS
from library import ALL
from rig import sub, norm, dot


class DescriptionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.exercises = {ex.name: ex.build() for ex in (make() for make in ALL)}

    def pose(self, name, key):
        ex = self.exercises[name]
        return ex._solve_frame(ex.poses[key], ex.base)

    def assertNear(self, a, b, tolerance=0.001):
        self.assertLess(math.dist(a, b), tolerance)

    def angle(self, a, b, c):
        u, v = sub(a, b), sub(c, b)
        return math.degrees(math.acos(max(-1, min(1, dot(u, v) / (norm(u) * norm(v))))))

    def test_every_seed_description_has_an_authored_animation(self):
        seed = Path(__file__).resolve().parents[3] / 'PTHelper/Services/SeedData.swift'
        names = re.findall(r'Exercise\(name: "([^"]+)"', seed.read_text())
        self.assertEqual(len(names), 41)
        self.assertEqual(set(names), set(self.exercises))

    def test_all_loops_and_limb_lengths(self):
        for name, ex in self.exercises.items():
            with self.subTest(name=name):
                for j in ex.frames3d[0]:
                    self.assertNear(ex.frames3d[0][j], ex.frames3d[-1][j], 0.035)
                for f in ex.frames3d:
                    for side in 'lr':
                        for a, b, length in [('Hip', 'Knee', .44), ('Knee', 'Ankle', .43),
                                             ('Shoulder', 'Elbow', ex.arm_length), ('Elbow', 'Hand', ex.arm_length)]:
                            self.assertAlmostEqual(math.dist(f[side+a], f[side+b]), length, places=5)

    def test_straight_leg_raise_stops_at_bent_knee_height(self):
        f = self.pose('Straight Leg Raises', 'up')
        self.assertLess(abs(f['rAnkle'][1] - f['lKnee'][1]), .035)
        self.assertGreater(self.angle(f['rHip'], f['rKnee'], f['rAnkle']), 179)

    def test_clamshell_keeps_hips_and_feet_together(self):
        rest = self.pose('Clamshells', 'closed')
        up = self.pose('Clamshells', 'open')
        self.assertGreater(up['lKnee'][1], rest['lKnee'][1] + .06)
        for f in self.exercises['Clamshells'].frames3d:
            for side in 'lr':
                self.assertNear(f[side+'Hip'], rest[side+'Hip'])
            for j in ['Ankle', 'Ball', 'Toe', 'Heel']:
                self.assertAlmostEqual(math.dist(f['l'+j], f['r'+j]), .065, places=5)

    def test_bridge_is_a_straight_shoulder_hip_knee_line(self):
        f = self.pose('Glute Bridges', 'up')
        # Compare midline shoulder/root with the leg in the sagittal plane.
        shoulder = (0, f['lShoulder'][1], f['lShoulder'][2])
        hip = (0, f['lHip'][1], f['lHip'][2])
        knee = (0, f['lKnee'][1], f['lKnee'][2])
        self.assertGreater(self.angle(shoulder, hip, knee), 175)

    def test_bird_dog_and_dead_bug_use_opposite_limbs(self):
        for name, neutral in [('Bird Dog', 'rest'), ('Dead Bug', 'start')]:
            rest = self.pose(name, neutral)
            for key, arm, leg, still_arm, still_leg in [('a', 'r', 'l', 'l', 'r'), ('b', 'l', 'r', 'r', 'l')]:
                f = self.pose(name, key)
                self.assertGreater(math.dist(f[arm+'Hand'], rest[arm+'Hand']), .3)
                self.assertGreater(math.dist(f[leg+'Ankle'], rest[leg+'Ankle']), .3)
                self.assertNear(f[still_arm+'Hand'], rest[still_arm+'Hand'])
                self.assertNear(f[still_leg+'Knee'], rest[still_leg+'Knee'])
                self.assertNear(f['root'], rest['root'])

    def test_balance_reaches_with_arm_opposite_lifted_leg(self):
        name = 'Single Leg Balance with Arm Reach'
        rest = self.pose(name, 'stand')
        for key in ['fwd', 'side', 'diag']:
            with self.subTest(reach=key):
                f = self.pose(name, key)
                self.assertGreater(f['rBall'][1], rest['rBall'][1] + .08)
                self.assertGreater(math.dist(f['lHand'], rest['lHand']), .3)
        for f in self.exercises[name].frames3d:
            for joint in ['lHip', 'lKnee', 'lAnkle', 'lBall']:
                self.assertNear(f[joint], rest[joint])
            # Allow the small balance-related trunk tilt, but no right-arm reach.
            self.assertNear(f['rHand'], rest['rHand'], .035)

    def test_balance_diagonal_reaches_down_across_toward_raised_foot(self):
        name = 'Single Leg Balance with Arm Reach'
        rest = self.pose(name, 'lifted')
        reach = self.pose(name, 'diag')
        # +x is the figure's left: the left hand must cross to the raised right leg's side.
        self.assertLess(reach['lHand'][0], reach['root'][0] - .1)
        self.assertLess(reach['lHand'][1], reach['lShoulder'][1] - .3)
        self.assertLess(math.dist(reach['lHand'], reach['rAnkle']),
                        math.dist(rest['lHand'], rest['rAnkle']))
        self.assertEqual(self.exercises[name].foreground_arm, 'l')

    def test_fixed_feet_and_rear_calf_knee(self):
        for name in ['Terminal Knee Extension', 'Calf Stretch (Gastrocnemius)', 'Wall Sit', 'Hip Circles']:
            frames = self.exercises[name].frames3d
            for f in frames:
                for j in ['lHeel', 'rHeel', 'lBall', 'rBall']:
                    self.assertNear(f[j], frames[0][j], .005)
        f = self.pose('Calf Stretch (Gastrocnemius)', 'lean')
        self.assertGreater(self.angle(f['lHip'], f['lKnee'], f['lAnkle']), 175)

    def test_calf_knees_bend_forward_and_rear_leg_stays_straight_throughout(self):
        ex = self.exercises['Calf Stretch (Gastrocnemius)']
        for index, frame in enumerate(ex.frames3d):
            with self.subTest(frame=index):
                for side in 'lr':
                    hip, knee, ankle = (frame[side + joint] for joint in ('Hip', 'Knee', 'Ankle'))
                    # In this wall-facing pose, +z is forward. Compare the knee to the
                    # hip–ankle line at the knee's height; a negative offset is hyperextension.
                    fraction = (knee[1] - hip[1]) / (ankle[1] - hip[1])
                    straight_z = hip[2] + fraction * (ankle[2] - hip[2])
                    self.assertGreaterEqual(knee[2] - straight_z, 0, f'{side} knee bends backward')
                self.assertGreater(self.angle(frame['lHip'], frame['lKnee'], frame['lAnkle']), 177)
                for joint in ['lHeel', 'rHeel', 'lBall', 'rBall']:
                    self.assertNear(frame[joint], ex.frames3d[0][joint])
                if index:
                    for joint in ['lKnee', 'rKnee']:
                        self.assertLess(math.dist(frame[joint], ex.frames3d[index - 1][joint]), .03)

    def test_step_up_knees_bend_forward_without_flipping(self):
        ex = self.exercises['Step Ups']
        for index, frame in enumerate(ex.frames3d):
            with self.subTest(frame=index):
                for side in 'lr':
                    hip, knee, ankle = (frame[side + joint] for joint in ('Hip', 'Knee', 'Ankle'))
                    fraction = (knee[1] - hip[1]) / (ankle[1] - hip[1])
                    straight_z = hip[2] + fraction * (ankle[2] - hip[2])
                    self.assertGreaterEqual(knee[2] - straight_z, 0, f'{side} knee bends backward')
                    if index:
                        previous = ex.frames3d[index - 1][side + 'Knee']
                        self.assertLess(math.dist(knee, previous), .10, f'{side} knee flips direction')

    def test_pelvic_tilt_is_a_small_straight_torso_hip_lift(self):
        rest = self.pose('Pelvic Tilts', 'rest')
        tilt = self.pose('Pelvic Tilts', 'tilt')
        bridge = self.pose('Glute Bridges', 'up')
        lift = tilt['root'][1] - rest['root'][1]
        self.assertGreater(lift, .03)
        self.assertLess(lift, (bridge['root'][1] - rest['root'][1]) * .6)
        for f in self.exercises['Pelvic Tilts'].frames3d:
            self.assertGreater(self.angle(f['root'], f['lumbar'], f['chest']), 179)
            for joint in ['chest', 'lAnkle', 'rAnkle', 'lHand', 'rHand']:
                self.assertNear(f[joint], rest[joint])
        for side in 'lr':
            self.assertLess(tilt[side+'Knee'][2], rest[side+'Knee'][2] - .01)

    def test_it_band_hands_remain_on_hips_with_bent_elbows(self):
        for f in self.exercises['IT Band Stretch'].frames3d:
            for side in 'lr':
                self.assertLess(math.dist(f[side+'Hand'], f[side+'Hip']), .11)
                self.assertLess(self.angle(f[side+'Shoulder'], f[side+'Elbow'], f[side+'Hand']), 150)

    def test_quad_stretch_near_elbow_bends_up(self):
        f = self.pose('Quad Stretch', 'stretch')
        shoulder, elbow, hand = (f['l'+j] for j in ['Shoulder', 'Elbow', 'Hand'])
        self.assertGreater(elbow[1], (shoulder[1] + hand[1]) / 2 + .03)
        self.assertNear(hand, f['lAnkle'])

    def test_cross_body_support_and_crossed_chest_arms_are_in_front(self):
        f = self.pose('Shoulder Cross-Body Stretch', 'stretch')
        self.assertGreater(f['rElbow'][2], f['chest'][2] + .05)
        self.assertLess(f['rElbow'][1], f['rHand'][1] - .1)
        self.assertLess(math.dist(f['rHand'], f['lElbow']), .11)
        for name in ['Shoulder Cross-Body Stretch', 'Thoracic Rotation']:
            self.assertTrue(self.exercises[name].arms_in_front)
        for f in self.exercises['Thoracic Rotation'].frames3d:
            # The torso's forward axis follows its rotation; both elbows remain ahead of it.
            across = sub(f['lShoulder'], f['rShoulder'])
            forward = (-across[2], 0, across[0])
            for side, other in [('l', 'r'), ('r', 'l')]:
                self.assertGreater(dot(sub(f[side+'Elbow'], f['chest']), forward), 0)
                self.assertLess(f[side+'Elbow'][1], f['chest'][1] - .08)
                self.assertLess(math.dist(f[side+'Hand'], f[other+'Shoulder']), .12)

    def test_lumbar_flexion_keeps_hips_knees_and_ankles_fixed(self):
        frames = self.exercises['Lumbar Flexion/Extension'].frames3d
        for f in frames:
            for side in 'lr':
                for joint in ['Hip', 'Knee', 'Ankle']:
                    self.assertNear(f[side+joint], frames[0][side+joint])

    def test_shoulder_circles_gently_lift_shoulders_and_keep_elbows_back(self):
        frames = self.exercises['Shoulder Circles'].frames3d
        for f in frames:
            for joint in f:
                if not joint.endswith(('Shoulder', 'Elbow', 'Hand')):
                    self.assertNear(f[joint], frames[0][joint])
            self.assertAlmostEqual(f['lShoulder'][1], f['rShoulder'][1], places=5)
            for side in 'lr':
                shoulder, elbow, hand = (f[side+j] for j in ['Shoulder', 'Elbow', 'Hand'])
                fraction = (elbow[1] - shoulder[1]) / (hand[1] - shoulder[1])
                straight_z = shoulder[2] + fraction * (hand[2] - shoulder[2])
                self.assertLess(elbow[2], straight_z - .04)
        self.assertGreater(max(math.dist(f['lHand'], frames[0]['lHand']) for f in frames), .05)

        for side in 'lr':
            heights = [f[side+'Shoulder'][1] for f in frames]
            self.assertGreater(max(heights) - min(heights), .02)
            self.assertLess(max(heights) - min(heights), .04)
            highest = max(frames, key=lambda f: f[side+'Shoulder'][1])
            lowest = min(frames, key=lambda f: f[side+'Shoulder'][1])
            self.assertGreater(highest[side+'Hand'][1], lowest[side+'Hand'][1])

    def test_quadruped_hands_knees_and_shins_share_the_floor(self):
        for name, key in [('Bird Dog', 'rest'), ('Donkey Kicks', 'quad')]:
            ex = self.exercises[name]
            rest = self.pose(name, key)
            floor = rest['rKnee'][1]
            for side in 'lr':
                for joint in ['Hand', 'Knee', 'Ankle']:
                    self.assertAlmostEqual(rest[side+joint][1], floor, places=5)
                self.assertLess(self.angle(rest[side+'Shoulder'], rest[side+'Elbow'], rest[side+'Hand']), 165)
                self.assertGreater(self.angle(rest[side+'Shoulder'], rest[side+'Elbow'], rest[side+'Hand']), 145)
            for f in ex.frames3d:
                for joint in ['Hand', 'Knee', 'Ankle']:
                    self.assertAlmostEqual(min(f['l'+joint][1], f['r'+joint][1]), floor, delta=.0005)
                    for side in 'lr':
                        self.assertGreaterEqual(f[side+joint][1], floor - .0005)

    def test_wall_sit_elbows_never_lock(self):
        for f in self.exercises['Wall Sit'].frames3d:
            for side in 'lr':
                self.assertLess(self.angle(f[side+'Shoulder'], f[side+'Elbow'], f[side+'Hand']), 165)

    def test_explicit_short_holds_match_the_text(self):
        for name, pose, duration in [('Quad Sets', 'press', 5), ('Scapular Retraction', 'squeeze', 5),
                                     ('Short Arc Quads', 'straight', 2), ('Bird Dog', 'a', 2), ('Bird Dog', 'b', 2)]:
            self.assertIn((pose, duration), self.exercises[name].timeline)

    def test_full_alphabet_moves_only_the_ankle(self):
        self.assertEqual(''.join(LETTERS), 'ABCDEFGHIJKLMNOPQRSTUVWXYZ')
        ex = self.exercises['Ankle Alphabet']
        for f in ex.frames3d:
            for j in ['root', 'lHip', 'lKnee', 'lAnkle', 'rToe']:
                self.assertNear(f[j], ex.frames3d[0][j])

    def test_plank_support_and_alignment(self):
        f = self.pose('Plank', 'full')
        for side in 'lr':
            self.assertAlmostEqual(f[side+'Elbow'][2], f[side+'Shoulder'][2], places=5)
            self.assertLess(abs(f[side+'Ball'][1] - f[side+'Elbow'][1]), .02)
            self.assertGreater(self.angle(f[side+'Hip'], f[side+'Knee'], f[side+'Ankle']), 179)

    def test_seated_rotation_and_marching_keep_the_base_stable(self):
        for name, joints in [('Thoracic Rotation', ['root', 'lAnkle', 'rAnkle']),
                              ('Supine Marching', ['root', 'chest']),
                              ('Cervical Range of Motion', ['root', 'lShoulder', 'rShoulder'])]:
            frames = self.exercises[name].frames3d
            for f in frames:
                for j in joints:
                    self.assertNear(f[j], frames[0][j])


if __name__ == '__main__':
    unittest.main()
