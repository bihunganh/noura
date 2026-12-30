"""Compile a read-only lineage proof, then rehash every dependency each pass.

Only static validation is retained. No grant, expiry, worker or execution result
is cached. Audit observation never patches a frozen function or filesystem API.
"""
from contextvars import ContextVar
from dataclasses import dataclass
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import threading
import time


class SourceRejected(Exception):
    def __str__(self):
        return 'SOURCE_VALIDATION_REJECTED'


def require(value):
    if not value:
        raise SourceRejected()


def fingerprint(path):
    logical = Path(os.path.abspath(os.fspath(path)))
    resolved = logical.resolve(strict=True)
    require(resolved.is_file())
    # Actual bytes are read every pass; mtime/size is never a digest cache key.
    return str(resolved), hashlib.sha256(logical.read_bytes()).hexdigest()


_TRACE = ContextVar('noura_static_source_read_trace', default=None)


class ReadTrace:
    def __init__(self):
        self.files = {}
        self.trees = {}
        self.git = {}

    def file(self, value):
        if isinstance(value, int):  # subprocess pipe descriptor, not a source.
            return
        path = Path(os.path.abspath(os.fsdecode(value)))
        # Python's generated import cache was not part of any frozen source pin.
        if path.suffix == '.pyc':
            return
        key = str(path)
        if key not in self.files:
            self.files[key] = fingerprint(path)


def _observe(event, args):
    trace = _TRACE.get()
    if trace is None:
        return
    token = _TRACE.set(None)  # Hashing must not recursively observe itself.
    try:
        if event == 'open':
            path, mode, flags = args
            if isinstance(path, int):
                return
            if Path(os.fsdecode(path)).suffix == '.pyc':
                return
            require(not flags & (os.O_WRONLY | os.O_RDWR | os.O_CREAT | os.O_TRUNC | os.O_APPEND))
            trace.file(path)
        elif event == 'pathlib.Path.rglob':
            root, pattern = args[:2]
            require(pattern == '*')
            key = str(Path(root).absolute())
            observed = tree_files(key)
            require(key not in trace.trees or trace.trees[key] == observed)
            trace.trees[key] = observed
        elif event == 'subprocess.Popen':
            executable, command, cwd, _ = args
            allowed = {('branch', '--show-current'), ('rev-parse', 'HEAD'),
                       ('diff', '--cached', '--name-only')}
            if type(command) is str:  # Windows audits the serialized command.
                commands = {subprocess.list2cmdline(['git', *tail]): tail for tail in allowed}
                require(command in commands)
                tail = commands[command]
            else:
                require(isinstance(command, (list, tuple)) and command[0] == 'git')
                tail = tuple(command[1:])
                require(tail in allowed)
            repo = str(Path(cwd).resolve(strict=True))
            if repo not in trace.git:
                trace.git[repo] = {'commands': set(), 'state': git_state(repo)}
            trace.git[repo]['commands'].add(tail)
        elif event.startswith('socket.'):
            raise SourceRejected()
        elif event in {'os.remove','os.rename','os.rmdir','os.mkdir','os.chmod',
                       'os.truncate','os.link','os.symlink','os.system','os.exec','os.posix_spawn'}:
            raise SourceRejected()
    finally:
        _TRACE.reset(token)


sys.addaudithook(_observe)


def tree_files(root):
    resolved = Path(root).resolve(strict=True)
    require(resolved.is_dir())
    return str(resolved), tuple(sorted(x.relative_to(root).as_posix()
                                      for x in Path(root).rglob('*') if x.is_file()))


def git_state(repo):
    commands = [('branch', '--show-current'), ('rev-parse', 'HEAD'),
                ('diff', '--cached', '--name-only')]
    result = []
    for command in commands:
        value = subprocess.run(['git', *command], cwd=repo, check=True,
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        result.append(value.stdout.strip())
    return tuple(result)


@dataclass(frozen=True)
class PassResult:
    files: int
    trees: int
    git_repositories: int
    elapsed_seconds: float


class VerifiedSources:
    """Process-local static proof. Construction requires the real validator."""
    def __init__(self):
        raise SourceRejected()

    @classmethod
    def compile(cls, validator, *, expected_sha256=None):
        trace = ReadTrace()
        started = time.perf_counter()
        token = _TRACE.set(trace)
        bytecode_setting = sys.dont_write_bytecode
        sys.dont_write_bytecode = True  # Imports need no generated cache writes.
        try:
            value = validator()  # Original semantic/lineage checks, unmodified.
        finally:
            sys.dont_write_bytecode = bytecode_setting
            _TRACE.reset(token)
        require(trace.files)
        instance = object.__new__(cls)
        instance._files = dict(trace.files)
        instance._trees = dict(trace.trees)
        for repo, entry in trace.git.items():
            require(entry['commands'] == {
                ('branch', '--show-current'), ('rev-parse', 'HEAD'),
                ('diff', '--cached', '--name-only')})
        instance._git = {repo: entry['state'] for repo, entry in trace.git.items()}
        instance._lock = threading.RLock()
        instance.bootstrap_seconds = time.perf_counter() - started
        # Detect changes between the first observed read and completed proof.
        instance.verify()
        if expected_sha256:
            instance.add_expected(expected_sha256)
        return instance, value

    def add_expected(self, entries):
        """Add reviewed pins; duplicate inputs must agree, never override."""
        with self._lock:
            for path, expected in entries.items():
                require(type(expected) is str and len(expected) == 64)
                key = os.path.abspath(os.fspath(path))
                actual = fingerprint(key)
                require(actual[1] == expected)
                require(key not in self._files or self._files[key] == actual)
                self._files[key] = actual

    def add_inventory(self, root, relative_files):
        with self._lock:
            key=os.path.abspath(os.fspath(root))
            actual=tree_files(key)
            require(actual[1]==tuple(sorted(relative_files)))
            require(key not in self._trees or self._trees[key]==actual)
            self._trees[key]=actual

    def verify(self):
        started = time.perf_counter()
        with self._lock:
            for logical, expected in self._files.items():
                require(fingerprint(logical) == expected)
            for root, expected in self._trees.items():
                require(tree_files(root) == expected)
            for repo, expected in self._git.items():
                require(git_state(repo) == expected)
            return PassResult(len(self._files), len(self._trees), len(self._git),
                              time.perf_counter() - started)

    def metadata(self):
        return {'files': len(self._files), 'trees': len(self._trees),
                'git_repositories': len(self._git), 'bootstrap_seconds': self.bootstrap_seconds,
                'static_proof_only': True, 'authority_cached': False,
                'byte_hash_cache_across_passes': False}
