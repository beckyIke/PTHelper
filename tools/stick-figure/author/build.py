"""Build every authored exercise animation into the app bundle.

    python3 build.py [output_dir] [name filter]

Writes <exercise-name>.json (same naming as ExerciseAnimation.resourceName) to
PTHelper/Resources/ExerciseAnimations/ by default.
"""
import os, re, sys, traceback
from library import ALL
from cues import MOVEMENT_CUES
from icons import write_icon

out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '../../../PTHelper/Resources/ExerciseAnimations')
only = sys.argv[2].lower() if len(sys.argv) > 2 else None
os.makedirs(out, exist_ok=True)
icons_out = os.path.join(out, 'Icons')
os.makedirs(icons_out, exist_ok=True)

def resource_name(name):
    return '-'.join(w for w in re.split(r'[^a-z0-9]+', name.lower()) if w)

failures = 0
for make in ALL:
    try:
        ex = make()
        if only and only not in ex.name.lower():
            continue
        ex.cues = {**MOVEMENT_CUES.get(ex.name, {}), **ex.cues}
        ex.build()
        path = os.path.join(out, resource_name(ex.name) + '.json')
        animation = ex.export(path)
        write_icon(animation, os.path.join(icons_out, 'icon-' + os.path.basename(path)))
        print(f'{ex.name:38s} {len(ex.frames3d) / ex.fps:5.1f}s  → {os.path.basename(path)}')
    except Exception:
        failures += 1
        print('FAILED', make.__name__)
        traceback.print_exc()
sys.exit(1 if failures else 0)
