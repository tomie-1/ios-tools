"""Apply device-specific packaging adjustments to the staged /usr tree."""
import pathlib
import plistlib
import subprocess
import sys

root = pathlib.Path(sys.argv[1])
module = root / 'lib/node_modules/npm/node_modules/@npmcli/promise-spawn/lib/index.js'
source = module.read_text()
anchor = '  const proc = spawn(cmd, args, opts)'
if source.count(anchor) != 1:
    raise ValueError('Unexpected npm promise-spawn implementation')
# Only adjust cwd at the native spawn boundary. Keep virtual paths for npm's
# own file access and for executable lookup through RootHide.
source = source.replace(anchor, """  // libuv resolves addchdir_np dynamically on iOS. It expects a native cwd.
  if (process.platform === 'ios' && typeof opts.cwd === 'string' &&
      opts.cwd.startsWith('/rootfs/')) {
    opts = { ...opts, cwd: opts.cwd.slice('/rootfs'.length) }
  }
""" + anchor)
module.write_text(source)

binary = root / 'bin/node'
entitlements = pathlib.Path(__file__).with_name('entitlements.plist')
subprocess.run(['ldid', '-S' + str(entitlements), binary], check=True)
actual = plistlib.loads(subprocess.check_output(['ldid', '-e', binary]))
if actual != {'com.apple.private.security.no-container': True}:
    raise ValueError('Unexpected Node signing entitlements')
