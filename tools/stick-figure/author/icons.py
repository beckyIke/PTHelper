"""Compact still-pose resources for exercise row icons, drawn with the app's figure renderer."""
import json
import math


def write_icon(animation, path):
    frames = animation['frames']
    first = frames[0]
    # Match ExerciseAnimation.stillFrame: use the pose farthest from the starting position.
    working = max(frames, key=lambda pose: sum(math.dist(point, first[joint])
                                              for joint, point in pose.items()))
    # Full-body framing keeps ankle and other close-up exercises recognizable at row size.
    icon = {key: value for key, value in animation.items()
            if key not in ('frames', 'glows', 'trails', 'cues', 'focus')}
    icon['frames'] = [working]
    with open(path, 'w') as output:
        json.dump(icon, output, separators=(',', ':'))
