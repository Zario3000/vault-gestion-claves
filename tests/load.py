"""Carga fija, TLS local y solo datos del sandbox. CPU de proceso, 100% = un nucleo."""
import concurrent.futures
import json
import math
import os
from pathlib import Path
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "examples/python"))
from openbao_client import from_file


def sample(pid):
    if os.name == "nt":
        return sample_windows(pid)
    proc = Path("/proc") / str(pid)
    stat = (proc / "stat").read_text().rsplit(")", 1)[1].split()
    cpu = (int(stat[11]) + int(stat[12])) / os.sysconf("SC_CLK_TCK")
    return time.monotonic(), cpu, int(stat[21]) * os.sysconf("SC_PAGE_SIZE") / 1048576


def sample_windows(pid):
    """Medición auxiliar para el sandbox de desarrollo sin instalar psutil."""
    import ctypes as c
    from ctypes import wintypes as w
    kernel = c.WinDLL("kernel32", use_last_error=True)
    kernel.OpenProcess.restype = w.HANDLE
    handle = w.HANDLE(kernel.OpenProcess(0x0410, False, pid))
    if not handle:
        raise c.WinError(c.get_last_error())
    try:
        times = [c.c_ulonglong() for _ in range(4)]
        if not kernel.GetProcessTimes(handle, *(c.byref(x) for x in times)):
            raise c.WinError(c.get_last_error())
        class Counters(c.Structure):
            _fields_ = [("size", w.DWORD), ("faults", w.DWORD),
                        ("peak", c.c_size_t), ("rss", c.c_size_t),
                        ("remaining", c.c_size_t * 6)]
        mem = Counters()
        mem.size = c.sizeof(mem)
        if not kernel.K32GetProcessMemoryInfo(handle, c.byref(mem), mem.size):
            raise c.WinError(c.get_last_error())
        return time.monotonic(), (times[2].value + times[3].value) / 1e7, mem.rss / 1048576
    finally:
        kernel.CloseHandle(handle)


def measure(client, pid, workers):
    def call(i):
        start = time.monotonic()
        try:
            if i % 2:
                client.read_secret("app")
            else:
                client.encrypt("demo")
            return (time.monotonic() - start) * 1000
        except Exception:
            return None

    before, cpu, rss = sample(pid)
    values = []
    if not workers:
        time.sleep(2)
    else:
        with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
            jobs = [pool.submit(call, i) for i in range(120)]
            pending = set(jobs)
            while pending:
                _, pending = concurrent.futures.wait(pending, timeout=0.05)
                rss = max(rss, sample(pid)[2])
            values = [job.result() for job in jobs]
    end, used, final = sample(pid)
    elapsed = end - before
    ok = sorted(x for x in values if x is not None)
    output = dict(group=client.key, concurrency=workers, seconds=round(elapsed, 3),
                  requests=len(values), errors=len(values)-len(ok), success_per_s=round(len(ok)/elapsed, 2),
                  cpu_pct=round(100*(used-cpu)/elapsed, 2), rss_peak_mib=round(max(rss, final), 2))
    for p in (50, 95, 99):
        output[f"p{p}_ms"] = round(ok[math.ceil(len(ok)*p/100)-1], 2) if ok else None
    print(json.dumps(output), flush=True)
    if output["errors"]:
        sys.exit("Error durante carga")


def main():
    if os.getenv("BAO_TEST_ISOLATED") != "1":
        sys.exit("Solo sandbox")
    client = from_file(sys.argv[1])
    pid = int(sys.argv[2])
    if client.addr != "https://127.0.0.1:18200" or pid < 1:
        sys.exit("Destino no permitido")
    try:
        for _ in range(5):
            client.read_secret("app")
        for workers in (0, 1, 5, 10, 20):
            measure(client, pid, workers)
    finally:
        client.close()


if __name__ == "__main__":
    main()
