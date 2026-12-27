"""Compare raw and translated cwd on a RootHide phone before building Node."""
import ctypes as c
import os
import tempfile

system = c.CDLL('/usr/lib/libSystem.B.dylib')
root = c.CDLL('/usr/lib/libvrootapi.dylib')
translate = c.CDLL('/usr/lib/libroothide.dylib').jbroot
translate.argtypes = [c.c_char_p]
translate.restype = c.c_char_p

def probe(path):
    actions = c.c_void_p()
    status = system.posix_spawn_file_actions_init(c.byref(actions))
    if status:
        raise OSError(status, os.strerror(status))
    try:
        status = root.posix_spawn_file_actions_addchdir_np(c.byref(actions), path)
        if status:
            return status
        args = (c.c_char_p * 4)(b'/bin/sh', b'-c', b'test -f ./probe', None)
        env = (c.c_char_p * 2)(b'PATH=/usr/bin:/bin', None)
        pid = c.c_int()
        status = root.posix_spawn(c.byref(pid), b'/bin/sh', c.byref(actions), None, args, env)
        if status:
            return status
        return 'ok' if os.waitpid(pid.value, 0)[1] == 0 else 'wrong directory'
    finally:
        system.posix_spawn_file_actions_destroy(c.byref(actions))

with tempfile.TemporaryDirectory(dir='/var/mobile', prefix='.ios-tools-') as d:
    open(d + '/probe', 'x').close()
    for name, path, expected in [('virtual', d, 'ok'), ('real', os.path.realpath(d), 'ok'),
                                 ('missing', d + '/missing', 2)]:
        raw = os.fsencode(path)
        native = translate(raw)
        if not native:
            raise RuntimeError('jbroot conversion failed')
        before, after = probe(raw), probe(native)
        print(name, 'raw', before, 'translated', after)
        if after != expected:
            raise RuntimeError('unexpected cwd mapping for ' + name)
