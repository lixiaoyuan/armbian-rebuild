"""Check the animation without a display server or pygame on the CI host."""
from pathlib import Path
import runpy

src = Path('userpatches/extensions/rkx-atv')
splash = runpy.run_path(str(src / 'splash.py'))
level = splash['brightness']
period = splash['PERIOD']
values = [level(i * period / 100) for i in range(101)]
assert values[0] == values[-1] == min(values) >= 90
assert values[50] == max(values) == 255
assert values == values[::-1]
assert values[:51] == sorted(values[:51])
assert max(abs(a - b) for a, b in zip(values, values[1:])) <= 6
assert level(5 * period) == values[0]
