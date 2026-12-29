#!/bin/sh
# Raises the patch version (0.1.1 -> 0.1.2) and the build number in
# project.yml, then regenerates the Xcode project. Run before every build
# that goes to a device or TestFlight.
set -e
cd "$(dirname "$0")/.."
python3 - <<'PY'
import re
p = "project.yml"
s = open(p).read()
v = re.search(r'MARKETING_VERSION: "(\d+)\.(\d+)\.(\d+)"', s)
b = re.search(r'CURRENT_PROJECT_VERSION: "(\d+)"', s)
new_v = f"{v[1]}.{v[2]}.{int(v[3]) + 1}"
new_b = str(int(b[1]) + 1)
s = s.replace(v[0], f'MARKETING_VERSION: "{new_v}"').replace(b[0], f'CURRENT_PROJECT_VERSION: "{new_b}"')
open(p, "w").write(s)
print(f"{new_v} ({new_b})")
PY
xcodegen generate -q
