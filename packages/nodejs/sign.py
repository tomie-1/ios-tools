"""Apply device-specific signing and entitlement verification to the staged /usr tree."""
import pathlib
import plistlib
import subprocess
import sys

root = pathlib.Path(sys.argv[1])
binary = root / 'bin/node'
entitlements = pathlib.Path(__file__).with_name('entitlements.plist')
subprocess.run(['ldid', '-S' + str(entitlements), binary], check=True)
actual = plistlib.loads(subprocess.check_output(['ldid', '-e', binary]))
expected = plistlib.loads(entitlements.read_bytes())
if actual != expected:
    raise ValueError(f'Unexpected Node signing entitlements: {actual!r} != {expected!r}')
