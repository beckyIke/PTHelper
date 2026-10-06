"""Single-line capital letters for ankle-only toe tracing, in a [-1, 1] box."""
import math

def arc(start, end, count=12, rx=1, ry=1):
    return [(rx * math.cos(math.radians(start + (end - start) * i / count)),
             ry * math.sin(math.radians(start + (end - start) * i / count))) for i in range(count + 1)]

LETTERS = {
    'A': [(-1, -1), (0, 1), (1, -1), (0.5, 0), (-0.5, 0)],
    'B': [(-1, -1), (-1, 1), (0.3, 1), (0.8, 0.6), (0.3, 0), (-1, 0),
          (0.4, 0), (1, -0.5), (0.4, -1), (-1, -1)],
    'C': arc(45, 315),
    'D': [(-1, -1), (-1, 1), (0, 1), (0.7, 0.7), (1, 0), (0.7, -0.7), (0, -1), (-1, -1)],
    'E': [(1, 1), (-1, 1), (-1, 0), (0.7, 0), (-1, 0), (-1, -1), (1, -1)],
    'F': [(1, 1), (-1, 1), (-1, 0), (0.7, 0), (-1, 0), (-1, -1)],
    'G': arc(45, 315) + [(1, -0.2), (0.1, -0.2)],
    'H': [(-1, 1), (-1, -1), (-1, 0), (1, 0), (1, 1), (1, -1)],
    'I': [(-0.7, 1), (0.7, 1), (0, 1), (0, -1), (-0.7, -1), (0.7, -1)],
    'J': [(-0.4, 1), (1, 1), (0.5, 1), (0.5, -0.6), (0, -1), (-0.6, -0.9), (-1, -0.4)],
    'K': [(-1, 1), (-1, -1), (-1, 0), (1, 1), (-1, 0), (1, -1)],
    'L': [(-1, 1), (-1, -1), (1, -1)],
    'M': [(-1, -1), (-1, 1), (0, -0.2), (1, 1), (1, -1)],
    'N': [(-1, -1), (-1, 1), (1, -1), (1, 1)],
    'O': arc(90, 450),
    'P': [(-1, -1), (-1, 1), (0.4, 1), (1, 0.5), (0.4, 0), (-1, 0)],
    'Q': arc(90, 450) + [(0.7, 0.7), (1, 0), (0.7, -0.7), (0.3, -0.3), (1, -1)],
    'R': [(-1, -1), (-1, 1), (0.4, 1), (1, 0.5), (0.4, 0), (-1, 0), (0, 0), (1, -1)],
    'S': [(0.9, 0.7), (0.4, 1), (-0.4, 1), (-1, 0.6), (-0.8, 0.2), (0.7, -0.2),
          (1, -0.6), (0.4, -1), (-0.4, -1), (-0.9, -0.7)],
    'T': [(-1, 1), (1, 1), (0, 1), (0, -1)],
    'U': [(-1, 1), (-1, -0.5), (-0.6, -1), (0.6, -1), (1, -0.5), (1, 1)],
    'V': [(-1, 1), (0, -1), (1, 1)],
    'W': [(-1, 1), (-0.6, -1), (0, 0.3), (0.6, -1), (1, 1)],
    'X': [(-1, 1), (1, -1), (0, 0), (1, 1), (-1, -1)],
    'Y': [(-1, 1), (0, 0), (1, 1), (0, 0), (0, -1)],
    'Z': [(-1, 1), (1, 1), (-1, -1), (1, -1)],
}


def letter_trails(poses, timeline, fps):
    """Readable front-on drawings driven by the same ankle angles and timing as the foot.

    Keep each letter through its final hold, and lift the pen while repositioning between letters.
    """
    trails, frame = [], 0
    for step, seconds in timeline:
        count = max(1, int(round(seconds * fps)))
        keys = step.split('>')
        if keys[0][0] == keys[-1][0]:
            if not trails or trails[-1]['drawing']['startFrame'] + len(trails[-1]['drawing']['points']) != frame:
                trails.append({'joint': 'lToe', 'frames': 300, 'resetOnCue': True,
                               'color': 'secondary', 'fades': False,
                               'drawing': {'startFrame': frame, 'points': []}})
            a, b = (poses[key]['lAnkle'] for key in (keys[0], keys[-1]))
            for i in range(count):
                w = i / count
                trails[-1]['drawing']['points'].append([
                    round((a['evert'] + (b['evert'] - a['evert']) * w) / 24, 5),
                    round((a['dorsi'] + (b['dorsi'] - a['dorsi']) * w) / 22, 5)])
        frame += count
    return trails
