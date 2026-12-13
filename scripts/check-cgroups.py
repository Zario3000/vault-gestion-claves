"""Lectura de cgroups v2. No modifica el servicio de la VM."""
import json
import subprocess
import sys
from pathlib import Path


def inspect(path, required=False):
    result = {}
    for name in ("cpu.max", "cpu.stat", "memory.current", "memory.high", "memory.max",
                 "memory.swap.max", "memory.events"):
        result[name] = (path / name).read_text().strip()
    if required:
        quota, period = result["cpu.max"].split()
        if (quota != period or result["memory.high"] != str(384 * 1024**2)
                or result["memory.max"] != str(512 * 1024**2) or result["memory.swap.max"] != "0"):
            raise ValueError("No se detectaron los limites del perfil 20-resources")
    return result


if __name__ == "__main__":
    root = Path("/sys/fs/cgroup")
    group = subprocess.check_output(["systemctl", "show", "openbao.service",
                                     "-p", "ControlGroup", "--value"], text=True).strip()
    path = (root / group.lstrip("/")).resolve()
    if not group or root not in path.parents or not (root / "cgroup.controllers").exists():
        sys.exit("Se requiere openbao.service activo y cgroups v2")
    print(json.dumps(inspect(path, "--require-limits" in sys.argv), indent=2))
