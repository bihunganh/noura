"""Windows 11 owned-process lifetime supervision; no shell or taskkill fallback.

An unnamed Job Object owns a child before its initial thread is resumed. All
remaining job members are terminated and ActiveProcesses must reach zero before
run_owned returns, even when the original process exited successfully. A caller
must retain its repository lock on CleanupFailure. This is lifecycle management,
not a replacement for the agent's filesystem/network permissions.

Primary API references (Microsoft Learn):
https://learn.microsoft.com/windows/win32/api/jobapi2/nf-jobapi2-createjobobjectw
https://learn.microsoft.com/windows/win32/api/jobapi2/nf-jobapi2-assignprocesstojobobject
https://learn.microsoft.com/windows/win32/api/jobapi2/nf-jobapi2-queryinformationjobobject
https://learn.microsoft.com/windows/win32/api/jobapi2/nf-jobapi2-terminatejobobject
https://learn.microsoft.com/windows/win32/api/tlhelp32/nf-tlhelp32-thread32first
https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-resumethread
"""
from __future__ import annotations

import ctypes
import math
import os
import subprocess
import threading
import time


class SupervisionError(RuntimeError):
    """The owned subprocess could not run safely or exceeded its time limit."""


class CleanupFailure(SupervisionError):
    """Quiescence was not proven; the caller must preserve its repository lock."""


CLEANUP_SECONDS = 5.0
CREATE_SUSPENDED = 0x00000004
CREATE_NEW_PROCESS_GROUP = 0x00000200
CREATE_NO_WINDOW = 0x08000000
JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000
JOB_OBJECT_LIMIT_ACTIVE_PROCESS = 0x00000008
JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS = 9
JOB_OBJECT_BASIC_ACCOUNTING_INFORMATION_CLASS = 1
JOB_OBJECT_BASIC_PROCESS_ID_LIST_CLASS = 3
JOB_OBJECT_ASSOCIATE_COMPLETION_PORT_CLASS = 7
JOB_OBJECT_MSG_NEW_PROCESS = 6
PRIVATE_COMPLETION_KEY = 1
TH32CS_SNAPTHREAD = 0x00000004
THREAD_SUSPEND_RESUME = 0x0002
THREAD_QUERY_LIMITED_INFORMATION = 0x0800
PROCESS_TERMINATE = 0x0001
PROCESS_SET_QUOTA = 0x0100
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
ERROR_NO_MORE_FILES = 18
ERROR_MORE_DATA = 234
ERROR_INVALID_PARAMETER = 87
SYNCHRONIZE = 0x00100000
WAIT_OBJECT_0 = 0
WAIT_TIMEOUT = 258

# Fixed-width Windows ABI types (not platform c_long aliases).
DWORD = ctypes.c_uint32
LONG = ctypes.c_int32
BOOL = ctypes.c_int32
HANDLE = ctypes.c_void_p
SIZE_T = ctypes.c_size_t
LARGE_INTEGER = ctypes.c_int64
ULONGLONG = ctypes.c_uint64
INVALID_HANDLE_VALUE = ctypes.c_void_p(-1).value


class JOBOBJECT_BASIC_LIMIT_INFORMATION(ctypes.Structure):
    _fields_ = [
        ('PerProcessUserTimeLimit', LARGE_INTEGER),
        ('PerJobUserTimeLimit', LARGE_INTEGER),
        ('LimitFlags', DWORD),
        ('MinimumWorkingSetSize', SIZE_T),
        ('MaximumWorkingSetSize', SIZE_T),
        ('ActiveProcessLimit', DWORD),
        ('Affinity', SIZE_T),
        ('PriorityClass', DWORD),
        ('SchedulingClass', DWORD),
    ]


class IO_COUNTERS(ctypes.Structure):
    _fields_ = [(name, ULONGLONG) for name in (
        'ReadOperationCount', 'WriteOperationCount', 'OtherOperationCount',
        'ReadTransferCount', 'WriteTransferCount', 'OtherTransferCount')]


class JOBOBJECT_EXTENDED_LIMIT_INFORMATION(ctypes.Structure):
    _fields_ = [
        ('BasicLimitInformation', JOBOBJECT_BASIC_LIMIT_INFORMATION),
        ('IoInfo', IO_COUNTERS),
        ('ProcessMemoryLimit', SIZE_T),
        ('JobMemoryLimit', SIZE_T),
        ('PeakProcessMemoryUsed', SIZE_T),
        ('PeakJobMemoryUsed', SIZE_T),
    ]


class JOBOBJECT_BASIC_ACCOUNTING_INFORMATION(ctypes.Structure):
    _fields_ = [
        ('TotalUserTime', LARGE_INTEGER), ('TotalKernelTime', LARGE_INTEGER),
        ('ThisPeriodTotalUserTime', LARGE_INTEGER), ('ThisPeriodTotalKernelTime', LARGE_INTEGER),
        ('TotalPageFaultCount', DWORD), ('TotalProcesses', DWORD),
        ('ActiveProcesses', DWORD), ('TotalTerminatedProcesses', DWORD),
    ]


class THREADENTRY32(ctypes.Structure):
    _fields_ = [
        ('dwSize', DWORD), ('cntUsage', DWORD), ('th32ThreadID', DWORD),
        ('th32OwnerProcessID', DWORD), ('tpBasePri', LONG), ('tpDeltaPri', LONG),
        ('dwFlags', DWORD),
    ]


class JOBOBJECT_ASSOCIATE_COMPLETION_PORT(ctypes.Structure):
    _fields_ = [('CompletionKey', HANDLE), ('CompletionPort', HANDLE)]


def _windows_api():
    if os.name != 'nt':
        raise SupervisionError('Owned Job Object supervision requires Windows 11; no weaker fallback is enabled')
    api = ctypes.WinDLL('kernel32', use_last_error=True)
    signatures = {
        'CreateJobObjectW': ([ctypes.c_void_p, ctypes.c_wchar_p], HANDLE),
        'SetInformationJobObject': ([HANDLE, ctypes.c_int, ctypes.c_void_p, DWORD], BOOL),
        'AssignProcessToJobObject': ([HANDLE, HANDLE], BOOL),
        'QueryInformationJobObject': ([HANDLE, ctypes.c_int, ctypes.c_void_p, DWORD, ctypes.POINTER(DWORD)], BOOL),
        'TerminateJobObject': ([HANDLE, DWORD], BOOL),
        'CloseHandle': ([HANDLE], BOOL),
        'OpenProcess': ([DWORD, BOOL, DWORD], HANDLE),
        'IsProcessInJob': ([HANDLE, HANDLE, ctypes.POINTER(BOOL)], BOOL),
        'WaitForSingleObject': ([HANDLE, DWORD], DWORD),
        'CreateIoCompletionPort': ([HANDLE, HANDLE, SIZE_T, DWORD], HANDLE),
        'GetQueuedCompletionStatus': ([HANDLE, ctypes.POINTER(DWORD),
                                      ctypes.POINTER(SIZE_T), ctypes.POINTER(HANDLE), DWORD], BOOL),
        'CreateToolhelp32Snapshot': ([DWORD, DWORD], HANDLE),
        'Thread32First': ([HANDLE, ctypes.POINTER(THREADENTRY32)], BOOL),
        'Thread32Next': ([HANDLE, ctypes.POINTER(THREADENTRY32)], BOOL),
        'OpenThread': ([DWORD, BOOL, DWORD], HANDLE),
        'GetProcessIdOfThread': ([HANDLE], DWORD),
        'ResumeThread': ([HANDLE], DWORD),
    }
    for name, (arguments, result) in signatures.items():
        function = getattr(api, name)
        function.argtypes = arguments
        function.restype = result
    return api


def _failure(operation, error_type=SupervisionError):
    code = ctypes.get_last_error()
    return error_type(f'{operation} failed with Windows error {code}')


class Job:
    """One private, noninheritable job. No breakaway or UI exceptions are set."""

    def __init__(self, api=None):
        self.api = api if api is not None else _windows_api()
        self.port = None
        self.handle = self.api.CreateJobObjectW(None, None)
        self.assigned_pid = None
        if not self.handle:
            raise _failure('CreateJobObjectW')
        limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION()
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        if not self.api.SetInformationJobObject(
                self.handle, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS,
                ctypes.byref(limits), ctypes.sizeof(limits)):
            error = _failure('SetInformationJobObject')
            self.close()
            raise error
        try:
            self.port = self.api.CreateIoCompletionPort(INVALID_HANDLE_VALUE, None, 0, 1)
            if not self.port:
                raise _failure('CreateIoCompletionPort owned job')
            association = JOBOBJECT_ASSOCIATE_COMPLETION_PORT(PRIVATE_COMPLETION_KEY, self.port)
            if not self.api.SetInformationJobObject(
                    self.handle, JOB_OBJECT_ASSOCIATE_COMPLETION_PORT_CLASS,
                    ctypes.byref(association), ctypes.sizeof(association)):
                raise _failure('SetInformationJobObject completion port')
            self.start_watcher()
        except BaseException:
            self.close()
            raise

    def start_watcher(self):
        """Retain birth handles while processes run, before first assignment."""
        self._birth_retained = {}
        self._birth_observed = []
        self._birth_error = None
        self._birth_stop = threading.Event()

        def watch():
            try:
                while not self._birth_stop.is_set():
                    self.capture_births(self._birth_retained, self._birth_observed,
                                        time.monotonic() + CLEANUP_SECONDS, wait_ms=20)
            except BaseException as error:
                self._birth_error = error

        self._birth_watcher = threading.Thread(target=watch, name='NouraJobBirths', daemon=True)
        self._birth_watcher.start()

    def stop_watcher(self, deadline):
        watcher = getattr(self, '_birth_watcher', None)
        if watcher is None:
            return
        self._birth_stop.set()
        if watcher.ident is None:
            self._birth_watcher = None
            return
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise CleanupFailure('Owned birth watcher stop exceeded cleanup deadline')
        watcher.join(remaining)
        if watcher.is_alive():
            raise CleanupFailure('Owned birth watcher did not stop before cleanup deadline')
        self._birth_watcher = None

    def watcher_error(self):
        return getattr(self, '_birth_error', None)

    def assign(self, process):
        if self.assigned_pid is not None:
            raise SupervisionError('Job already has an assigned root process')
        process_handle = self.api.OpenProcess(
            PROCESS_TERMINATE | PROCESS_SET_QUOTA | PROCESS_QUERY_LIMITED_INFORMATION,
            False, process.pid)
        if not process_handle:
            raise _failure('OpenProcess for suspended owned child')
        try:
            if not self.api.AssignProcessToJobObject(self.handle, process_handle):
                raise _failure('AssignProcessToJobObject')
            self.assigned_pid = process.pid
        finally:
            if not self.api.CloseHandle(process_handle):
                raise _failure('CloseHandle owned-process inspection handle')

    def resume(self, process, work_deadline):
        if self.assigned_pid != process.pid:
            raise SupervisionError('Cannot resume a process before owned-job assignment')
        snapshot = self.api.CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0)
        if snapshot in (None, INVALID_HANDLE_VALUE):
            raise _failure('CreateToolhelp32Snapshot')
        threads = []
        try:
            entry = THREADENTRY32()
            entry.dwSize = ctypes.sizeof(entry)
            found = self.api.Thread32First(snapshot, ctypes.byref(entry))
            if not found:
                raise _failure('Thread32First')
            while found:
                if entry.th32OwnerProcessID == process.pid:
                    threads.append(entry.th32ThreadID)
                entry.dwSize = ctypes.sizeof(entry)
                found = self.api.Thread32Next(snapshot, ctypes.byref(entry))
            if ctypes.get_last_error() != ERROR_NO_MORE_FILES:
                raise _failure('Thread32Next')
        finally:
            if not self.api.CloseHandle(snapshot):
                raise _failure('CloseHandle thread snapshot')
        # CREATE_SUSPENDED permits no user startup code; ambiguity fails closed.
        if len(threads) != 1:
            raise SupervisionError('Cannot uniquely identify the suspended initial thread')
        thread = self.api.OpenThread(THREAD_SUSPEND_RESUME | THREAD_QUERY_LIMITED_INFORMATION,
                                     False, threads[0])
        if not thread:
            raise _failure('OpenThread')
        try:
            if self.api.GetProcessIdOfThread(thread) != process.pid:
                raise SupervisionError('Initial thread identity changed')
            if time.monotonic() >= work_deadline:
                raise subprocess.TimeoutExpired(process.args, 0)
            previous_count = self.api.ResumeThread(thread)
            if previous_count == 0xFFFFFFFF:
                raise _failure('ResumeThread')
            if previous_count != 1:
                raise SupervisionError('Unexpected initial thread suspension count')
        finally:
            if not self.api.CloseHandle(thread):
                raise _failure('CloseHandle initial thread')

    def active_processes(self):
        return self.accounting()['active']

    def accounting(self):
        if not self.handle:
            raise CleanupFailure('Cannot prove quiescence after job handle closure')
        accounting = JOBOBJECT_BASIC_ACCOUNTING_INFORMATION()
        returned = DWORD()
        if not self.api.QueryInformationJobObject(
                self.handle, JOB_OBJECT_BASIC_ACCOUNTING_INFORMATION_CLASS,
                ctypes.byref(accounting), ctypes.sizeof(accounting), ctypes.byref(returned)):
            raise _failure('QueryInformationJobObject', CleanupFailure)
        if returned.value != ctypes.sizeof(accounting):
            raise CleanupFailure('Job accounting response has an unexpected size')
        return {'active': accounting.ActiveProcesses, 'total': accounting.TotalProcesses}

    def wait_empty(self, timeout=CLEANUP_SECONDS, *, clock=time.monotonic, sleep=time.sleep):
        if not isinstance(timeout, (int, float)) or not math.isfinite(timeout) or timeout <= 0:
            raise CleanupFailure('Cleanup deadline must be positive and finite')
        deadline = clock() + timeout
        while True:
            active = self.active_processes()
            remaining = deadline - clock()
            if remaining <= 0:
                raise CleanupFailure('Owned descendants did not quiesce before cleanup deadline')
            if active == 0:
                return
            sleep(min(0.02, remaining))

    def terminate_and_wait(self, timeout=CLEANUP_SECONDS):
        if not isinstance(timeout, (int, float)) or not math.isfinite(timeout) or timeout <= 0:
            raise CleanupFailure('Cleanup deadline must be positive and finite')
        deadline = time.monotonic() + timeout
        retained = getattr(self, '_birth_retained', {})
        observed = getattr(self, '_birth_observed', [])
        try:
            self.seal_for_cleanup(deadline)
            if self.active_processes() != 0:
                if not self.api.TerminateJobObject(self.handle, 1):
                    raise _failure('TerminateJobObject', CleanupFailure)
            self.stop_watcher(deadline)
            if self.watcher_error() is not None:
                raise CleanupFailure('Owned birth watcher failed: ' + str(self.watcher_error()))
            self.capture_births(retained, observed, deadline)
            self._retain_members(retained, deadline)
            while True:
                # Birth packets include members that already disappeared from
                # the live PID list; cumulative accounting detects lost packets.
                self.capture_births(retained, observed, deadline)
                for handle in retained.values():
                    remaining = deadline - time.monotonic()
                    if remaining <= 0:
                        raise CleanupFailure('Owned process handles exceeded cleanup deadline')
                    result = self.api.WaitForSingleObject(handle, max(1, math.ceil(remaining * 1000)))
                    if result == WAIT_TIMEOUT:
                        raise CleanupFailure('Owned process did not signal termination before cleanup deadline')
                    if result != WAIT_OBJECT_0:
                        raise _failure('WaitForSingleObject owned process', CleanupFailure)
                counts = self.accounting()
                if len(observed) > counts['total']:
                    raise CleanupFailure('Owned birth notifications exceed cumulative process count')
                if counts['active'] == 0 and len(observed) == counts['total']:
                    self.capture_births(retained, observed, deadline)
                    final = self.accounting()
                    if final == counts and len(observed) == final['total']:
                        # Bound the quiescence decision after its final native
                        # query; subsequent handle release is nonpreemptible.
                        if time.monotonic() >= deadline:
                            raise CleanupFailure('Final quiescence decision exceeded cleanup deadline')
                        return
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise CleanupFailure('Owned birth notification coverage/quiescence is incomplete')
                self.capture_births(retained, observed, deadline, wait_ms=min(20, math.ceil(remaining * 1000)))
        finally:
            watcher = getattr(self, '_birth_watcher', None)
            if watcher is not None and watcher.is_alive():
                # Do not race a still-running watcher by closing its handles.
                # close() retries bounded stop; uncertainty keeps the repo lock.
                raise CleanupFailure('Owned birth watcher remains active during cleanup')
            close_failed = False
            for handle in retained.values():
                if not self.api.CloseHandle(handle):
                    close_failed = True
            retained.clear()
            if close_failed:
                raise CleanupFailure('Cannot close retained owned-process handles')

    def seal_for_cleanup(self, deadline):
        """Close admission before enumeration without killing existing members.

        Limit zero rejects every later association. Already admitted processes
        remain members; private birth packets account for those that exit before
        the live PID enumeration. Failed admissions can conservatively quarantine
        cleanup if cumulative accounting has no matching birth notification.
        """
        if time.monotonic() >= deadline:
            raise CleanupFailure('Cleanup admission seal exceeded its deadline')
        limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION()
        returned = DWORD()
        if not self.api.QueryInformationJobObject(
                self.handle, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS,
                ctypes.byref(limits), ctypes.sizeof(limits), ctypes.byref(returned)):
            raise _failure('QueryInformationJobObject cleanup limits', CleanupFailure)
        if returned.value != ctypes.sizeof(limits):
            raise CleanupFailure('Cleanup limits response has an unexpected size')
        limits.BasicLimitInformation.LimitFlags |= (
            JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS)
        limits.BasicLimitInformation.ActiveProcessLimit = 0
        if time.monotonic() >= deadline:
            raise CleanupFailure('Cleanup admission seal exceeded its deadline')
        if not self.api.SetInformationJobObject(
                self.handle, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS,
                ctypes.byref(limits), ctypes.sizeof(limits)):
            raise _failure('SetInformationJobObject cleanup admission seal', CleanupFailure)

    def capture_births(self, retained, observed, deadline, wait_ms=0):
        """Drain private NEW_PROCESS packets; never assume best-effort delivery."""
        if not self.port:
            raise CleanupFailure('Owned job has no private birth-notification port')
        while time.monotonic() < deadline:
            message, key, payload = DWORD(), SIZE_T(), HANDLE()
            result = self.api.GetQueuedCompletionStatus(
                self.port, ctypes.byref(message), ctypes.byref(key), ctypes.byref(payload), wait_ms)
            wait_ms = 0
            if not result:
                if ctypes.get_last_error() == WAIT_TIMEOUT and payload.value is None:
                    return
                raise _failure('GetQueuedCompletionStatus owned job', CleanupFailure)
            if key.value != PRIVATE_COMPLETION_KEY:
                raise CleanupFailure('Owned job completion packet has an unexpected key')
            if message.value == JOB_OBJECT_MSG_NEW_PROCESS:
                pid = payload.value
                if not pid or pid > 0xFFFFFFFF:
                    raise CleanupFailure('Owned job birth packet has an invalid process ID')
                observed.append(pid)
                self._retain_pid(pid, retained, deadline)
        raise CleanupFailure('Owned birth-notification capture exceeded cleanup deadline')

    def process_ids(self, deadline):
        """Read the variable-length JobObjectBasicProcessIdList without truncation."""
        capacity = 64
        while time.monotonic() < deadline:
            buffer = ctypes.create_string_buffer(8 + capacity * ctypes.sizeof(SIZE_T))
            returned = DWORD()
            success = self.api.QueryInformationJobObject(
                self.handle, JOB_OBJECT_BASIC_PROCESS_ID_LIST_CLASS,
                buffer, ctypes.sizeof(buffer), ctypes.byref(returned))
            error = ctypes.get_last_error() if not success else 0
            assigned, count = (DWORD * 2).from_buffer(buffer)
            if success and count <= capacity and count >= assigned:
                return [int(pid) for pid in (SIZE_T * count).from_buffer(buffer, 8)]
            if not success and error != ERROR_MORE_DATA:
                raise _failure('QueryInformationJobObject process IDs', CleanupFailure)
            capacity = max(capacity * 2, assigned + 16)
            if capacity > 65536:
                raise CleanupFailure('Owned job process list exceeds supported bound')
        raise CleanupFailure('Owned process enumeration exceeded cleanup deadline')

    def _retain_members(self, retained, deadline):
        for pid in self.process_ids(deadline):
            self._retain_pid(pid, retained, deadline)

    def _retain_pid(self, pid, retained, deadline):
        if pid in retained:
            return
        if time.monotonic() >= deadline:
            raise CleanupFailure('Owned handle capture exceeded cleanup deadline')
        while True:
            handle = self.api.OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
            if handle:
                break
            error = ctypes.get_last_error()
            if error == ERROR_INVALID_PARAMETER:
                return  # Process object no longer exists, so no thread can run.
            remaining = deadline - time.monotonic()
            if error != 5 or remaining <= 0:
                raise CleanupFailure(f'OpenProcess owned job member PID {pid} failed with Windows error {error}')
            time.sleep(min(.002, remaining))
        keep = False
        try:
            member = BOOL()
            if not self.api.IsProcessInJob(handle, self.handle, ctypes.byref(member)):
                raise _failure('IsProcessInJob retained member', CleanupFailure)
            if not member.value:
                if self.api.WaitForSingleObject(handle, 0) != WAIT_OBJECT_0:
                    raise CleanupFailure('Enumerated process identity/job membership changed')
                return
            retained[pid] = handle
            keep = True
        finally:
            if not keep and not self.api.CloseHandle(handle):
                raise CleanupFailure('Cannot close inspected process handle')

    def close(self):
        self.stop_watcher(time.monotonic() + CLEANUP_SECONDS)
        failed = False
        retained = getattr(self, '_birth_retained', {})
        for handle in retained.values():
            if not self.api.CloseHandle(handle):
                failed = True
        retained.clear()
        for attribute in ('handle', 'port'):
            handle = getattr(self, attribute, None)
            setattr(self, attribute, None)
            if handle and not self.api.CloseHandle(handle):
                failed = True
        if failed:
            raise _failure('CloseHandle owned job/completion port', CleanupFailure)


def run_owned(argv, cwd, stdout, stderr, stdin, timeout, *, absolute_deadline=None):
    """Return root exit code only after all owned processes have stopped.

    Streams must be open files or DEVNULL, never captured PIPEs. Timeout raises
    SupervisionError after proven cleanup. An optional monotonic absolute deadline
    caps the work budget without including the separate cleanup budget.
    CleanupFailure always takes priority
    over a root success, timeout or cancellation because mutation may continue.
    """
    work_started = time.monotonic()
    if any(stream == subprocess.PIPE for stream in (stdout, stderr, stdin)):
        raise SupervisionError('Owned supervision requires file streams, not captured pipes')
    if not isinstance(argv, (list, tuple)) or not argv:
        raise SupervisionError('Owned supervision requires an argument vector')
    if (not isinstance(timeout, (int, float)) or isinstance(timeout, bool)
            or not math.isfinite(timeout) or timeout <= 0):
        raise SupervisionError('Owned subprocess requires a positive finite timeout')
    if absolute_deadline is not None and (
            not isinstance(absolute_deadline, (int, float))
            or isinstance(absolute_deadline, bool) or not math.isfinite(absolute_deadline)):
        raise SupervisionError('Owned subprocess requires a finite absolute deadline')
    work_deadline = work_started + timeout
    if absolute_deadline is not None:
        work_deadline = min(work_deadline, absolute_deadline)
    if work_started >= work_deadline:
        raise SupervisionError('Owned subprocess work deadline has already expired')
    job = Job()
    process = None
    result = None
    pending_error = None
    cleanup_error = None
    try:
        try:
            if time.monotonic() >= work_deadline:
                raise subprocess.TimeoutExpired(argv, timeout)
            process = subprocess.Popen(
                argv, cwd=cwd, stdin=stdin, stdout=stdout, stderr=stderr,
                shell=False, close_fds=True,
                creationflags=CREATE_SUSPENDED | CREATE_NEW_PROCESS_GROUP | CREATE_NO_WINDOW)
            job.assign(process)
            if work_deadline - time.monotonic() <= 0:
                raise subprocess.TimeoutExpired(argv, timeout)
            job.resume(process, work_deadline)
            remaining = work_deadline - time.monotonic()
            if remaining <= 0:
                raise subprocess.TimeoutExpired(argv, timeout)
            result = process.wait(timeout=remaining)
            if time.monotonic() >= work_deadline:
                raise subprocess.TimeoutExpired(argv, timeout)
        except BaseException as error:
            pending_error = error
    finally:
        try:
            if process is not None and job.assigned_pid is None:
                # Assignment failed before any initial user code could run. Stop
                # the suspended root explicitly; it is not yet owned by the job.
                if process.poll() is None:
                    process.kill()
                process.wait(timeout=CLEANUP_SECONDS)
            job.terminate_and_wait(CLEANUP_SECONDS)
            if process is not None:
                process.wait(timeout=CLEANUP_SECONDS)
        except BaseException as error:
            cleanup_error = error
        finally:
            try:
                job.close()  # KILL_ON_JOB_CLOSE is a final fail-closed safety net.
            except BaseException as error:
                cleanup_error = cleanup_error or error
    if cleanup_error is not None:
        owned_pid = process.pid if process is not None else None
        failure = CleanupFailure(f'Owned process cleanup could not be proven (owned PID {owned_pid}): {cleanup_error}')
        failure.owned_pid = owned_pid
        raise failure from cleanup_error
    if pending_error is not None:
        if isinstance(pending_error, subprocess.TimeoutExpired):
            raise SupervisionError('Owned subprocess exceeded its time limit; job is quiescent') from pending_error
        if isinstance(pending_error, OSError):
            raise SupervisionError('Owned subprocess could not start safely: ' + str(pending_error)) from pending_error
        raise pending_error
    return result
