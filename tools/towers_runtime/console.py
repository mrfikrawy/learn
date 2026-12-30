"""stdout and stderr as two streams that write wherever the console points right now.

A lesson often keeps a stream object, for example logging.StreamHandler() keeps sys.stderr.
If sys.stdout and sys.stderr were swapped for new StringIO objects, that handler would keep
writing to the old one. These streams stay the same objects for the whole run; only their
target changes, so capture() sees everything the program writes, in order, as the Xcode
console would show it.
"""

import io
import sys


class Stream(io.TextIOBase):
    def __init__(self, name, target):
        self.name = name
        self.targets = [target]

    def write(self, text):
        return self.targets[-1].write(text)

    def flush(self):
        flush = getattr(self.targets[-1], "flush", None)
        if flush:
            flush()

    def isatty(self):
        return False

    def writable(self):
        return True

    @property
    def encoding(self):
        return "utf-8"

    def push(self, target):
        self.targets.append(target)

    def pop(self):
        self.targets.pop()


class Console:
    def __init__(self, out, err):
        self.out = Stream("<stdout>", out)
        self.err = Stream("<stderr>", err)

    def install(self):
        sys.stdout, sys.stderr = self.out, self.err

    def capture(self, action, *args):
        """Run action and return everything it wrote to stdout and stderr."""
        buffer = io.StringIO()
        saved = sys.stdout, sys.stderr
        self.out.push(buffer)
        self.err.push(buffer)
        sys.stdout, sys.stderr = self.out, self.err
        try:
            action(*args)
        finally:
            sys.stdout, sys.stderr = saved
            self.out.pop()
            self.err.pop()
        return buffer.getvalue()
