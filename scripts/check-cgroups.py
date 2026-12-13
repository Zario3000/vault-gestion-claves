"""Diagnostico de solo lectura del cgroup v2 de openbao.service."""
import argparse
import json
import subprocess
import sys
from pathlib import Path


def inspect(path, required=False, *, root=Path("/sys/fs/cgroup")):
    root, path = root.resolve(), path.resolve()
    if root not in path.parents or not path.is_dir():
        raise ValueError(f"ControlGroup inexistente o fuera de cgroups v2: {path}")

    # El padre activa los controladores del servicio. El subtree_control
    # del propio servicio solo afecta a sus hijos.
    available = (root / "cgroup.controllers").read_text().split()
    enabled = (path.parent / "cgroup.subtree_control").read_text().split()
    controllers = (path / "cgroup.controllers").read_text().split()
    warnings = []
    result = {"ruta": str(path), "disponibles_raiz": available,
              "habilitados_padre": enabled, "controladores_servicio": controllers,
              "advertencias": warnings, "perfil_exigido": required}
    for controller in ("cpu", "memory"):
        if controller not in available:
            warnings.append(f"{controller} no disponible en la jerarquia v2")
        elif controller not in enabled:
            warnings.append(f"{controller} no habilitado en {path.parent}/cgroup.subtree_control")
        elif controller not in controllers:
            raise ValueError(f"{controller} habilitado por el padre pero ausente en {path}")

    # cpu.stat incluye uso incluso sin el controlador de cuotas.
    for name in ("cpu.stat", "cpu.max", "memory.current", "memory.events",
                 "memory.high", "memory.max", "memory.swap.max"):
        try:
            value = (path / name).read_text().strip()
        except FileNotFoundError:
            controller = name.split(".")[0]
            if (required or name == "cpu.stat" or
                    (controller in enabled and name != "memory.swap.max")):
                raise ValueError(f"Falta la interfaz requerida {path / name}. "
                                 f"Controladores del padre: {enabled}. "
                                 f"Diagnostico: {warnings}") from None
            warnings.append(f"{name} ausente, valor no verificable")
            result[name] = None
            continue
        if name in ("cpu.stat", "memory.events"):
            counters = dict(line.split() for line in value.splitlines())
            field = "usage_usec" if name == "cpu.stat" else "oom"
            if field not in counters or not all(v.isdecimal() for v in counters.values()):
                raise ValueError(f"Contadores invalidos en {path / name}")
        elif name == "cpu.max":
            quota, period = value.split()
            if not period.isdecimal() or int(period) <= 0 or not (
                    quota == "max" or (quota.isdecimal() and int(quota) > 0)):
                raise ValueError(f"Cuota invalida en {path / name}")
        elif not value.isdecimal() and not (name != "memory.current" and value == "max"):
            raise ValueError(f"Valor invalido en {path / name}")
        result[name] = value

    if required:
        if warnings:
            raise ValueError("Perfil obligatorio incompleto: " + ", ".join(warnings))
        quota, period = result["cpu.max"].split()
        expected = {"memory.high": str(384 * 1024**2), "memory.max": str(512 * 1024**2),
                    "memory.swap.max": "0"}
        errors = [f"{k}={result[k]} (esperado {v})" for k, v in expected.items() if result[k] != v]
        if quota != period:
            errors.append(f"cpu.max={result['cpu.max']} (esperado CPUQuota=100%)")
        if errors:
            raise ValueError("Perfil 20-resources incorrecto: " + ", ".join(errors))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--require-limits", action="store_true")
    args = parser.parse_args()
    root = Path("/sys/fs/cgroup")
    try:
        group = subprocess.check_output(["systemctl", "show", "openbao.service",
                                         "-p", "ControlGroup", "--value"], text=True).strip()
        if not group.startswith("/") or not (root / "cgroup.controllers").is_file():
            raise ValueError("Se requiere openbao.service activo y jerarquia cgroups v2")
        result = inspect(root / group.lstrip("/"), args.require_limits, root=root)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Fallo de cgroups: {exc}")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
