"""Supervise one local process group. Stdin and stdout use Erlang {packet, 4}."""

import ctypes
import json
import os
import select
import selectors
import signal
import struct
import subprocess
import sys
import tempfile
import time


OUTPUT_LIMIT = 8 * 1024 * 1024  # Per stream. Never return a truncated success or guard answer.
cancelled = False


def cancel(*_):
    global cancelled
    cancelled = True


def kill_group(pid):
    try:
        os.killpg(pid, signal.SIGKILL)
    except ProcessLookupError:
        pass


def reap_orphans(group):
    if sys.platform == 'linux':
        # Orphaned descendants are ours now that the leader has exited.
        while True:
            try:
                os.waitpid(-group, 0)
            except ChildProcessError:
                break


def capture(fd, output):
    try:
        chunk = os.read(fd, 65536)
    except BlockingIOError:
        return False
    if len(output) + len(chunk) > OUTPUT_LIMIT:
        raise OverflowError
    output.extend(chunk)
    return bool(chunk)


def wait_for_group(pid, deadline, streams):
    with selectors.DefaultSelector() as selector:
        selector.register(0, selectors.EVENT_READ)  # The port writes one frame, then only EOF.
        for fd, output in streams.items():
            os.set_blocking(fd, False)
            selector.register(fd, selectors.EVENT_READ, output)
        while True:
            remaining = deadline - time.monotonic()
            if cancelled:
                return b'C'
            if remaining <= 0:
                return b'T'
            # Observe exit without reaping: the unreaped leader pins the group ID.
            if os.waitid(os.P_PID, pid, os.WEXITED | os.WNOWAIT | os.WNOHANG):
                return b'X'
            for key, _ in selector.select(min(remaining, 0.02)):
                if key.fd == 0:
                    return b'C'
                if not capture(key.fd, key.data):
                    selector.unregister(key.fd)


def supervise(child, deadline):
    streams = {child.stdout.fileno(): bytearray(), child.stderr.fileno(): bytearray()}
    try:
        try:
            kind = wait_for_group(child.pid, deadline, streams)
        finally:
            kill_group(child.pid)
            status = child.wait()
            reap_orphans(child.pid)
        if kind == b'X':
            for fd, output in streams.items():
                while capture(fd, output):
                    pass
            return kind, status, *streams.values()
        return kind, 0, b'', b''
    except OverflowError:
        return b'L', 0, b'', b''
    finally:
        child.stdout.close()
        child.stderr.close()


def execute(request):
    with tempfile.TemporaryFile() as stdin:
        stdin.write(request['input'].encode())
        stdin.seek(0)
        deadline = time.monotonic() + request['timeout'] / 1000
        if cancelled or select.select([0], [], [], 0)[0]:
            return b'C', 0, b'', b''
        try:
            child = subprocess.Popen(request['argv'], stdin=stdin, stdout=subprocess.PIPE,
                                     stderr=subprocess.PIPE, start_new_session=True)
        except OSError as error:
            return b'E', 0, b'', os.fsencode(str(error))
        return supervise(child, deadline)


def main():
    for signum in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
        signal.signal(signum, cancel)
    if sys.platform == 'linux':
        # PR_SET_CHILD_SUBREAPER, including where PID 1 does not reap promptly.
        libc = ctypes.CDLL(None, use_errno=True)
        if libc.prctl(36, 1, 0, 0, 0) != 0:
            raise OSError(ctypes.get_errno(), 'PR_SET_CHILD_SUBREAPER')

    source = sys.stdin.buffer
    header = source.read(4)
    if not header:
        return
    (length,) = struct.unpack('>I', header)
    kind, status, out, err = execute(json.loads(source.read(length)))
    frame = struct.pack('>ciI', kind, status, len(out)) + bytes(out) + bytes(err)
    try:
        sys.stdout.buffer.write(struct.pack('>I', len(frame)) + frame)
        sys.stdout.buffer.flush()
    except BrokenPipeError:
        # The command group has already been cleaned up.
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())


if __name__ == '__main__':
    main()
