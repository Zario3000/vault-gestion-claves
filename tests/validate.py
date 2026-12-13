"""Punto de entrada de validacion integral en Ubuntu. Ejecutar sin sudo."""
from pathlib import Path
import argparse
import datetime
import json
import os
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--require-limits", action="store_true", help="Exigir el perfil 20-resources")
args = parser.parse_args()
os.chdir(root)
if sys.platform != "linux" or os.geteuid() == 0:
    sys.exit("Ejecutar en Ubuntu como usuario normal")
os.umask(0o077)
if subprocess.check_output(["git", "branch", "--show-current"], text=True).strip() != "jhon10-a":
    sys.exit("Se esperaba la rama jhon10-a")
if Path.home().resolve().is_relative_to(root):
    sys.exit("HOME debe estar fuera del repositorio")
out = Path(tempfile.mkdtemp(prefix="p4-final-", dir=Path.home()))
print("Evidencias:", out, flush=True)
env = {k: v for k, v in os.environ.items() if k in
       ("PATH", "HOME", "LANG", "LC_ALL", "USER", "TERM")}
env["PYTHONDONTWRITEBYTECODE"] = "1"
summary = {"utc": datetime.datetime.now(datetime.timezone.utc).isoformat(), "resultado": "INCOMPLETO",
           "limites_obligatorios": args.require_limits, "advertencias": []}
report = out/"resultado.json"


def save():
    report.write_text(json.dumps(summary, indent=2) + "\n")


def run(name, *args):
    print("==", name, "==", flush=True)
    with (out/(name+".txt")).open("w") as log:
        with subprocess.Popen(args, env=env, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True) as proc:
            for line in proc.stdout:
                log.write(line)
                print(line, end="", flush=True)
        summary[name] = proc.returncode
        if proc.returncode:
            summary["resultado"] = "FALLIDO"
            save()
            sys.exit("Fallo en " + name)
        save()


save()
for cmd in ("git", "bash", "bao", "node", "python3", "openssl", "shellcheck", "curl",
            "ss", "sha256sum", "systemctl", "systemd-analyze"):
    if not shutil.which(cmd):
        sys.exit("Falta " + cmd)
run("commit", "git", "log", "-1", "--format=%H %s")
run("estado", "git", "status", "--short", "--branch")
run("sistema", "uname", "-srmo")
for cmd in ("bao", "node", "shellcheck", "python3", "openssl"):
    run(cmd, cmd, "version" if cmd in ("bao", "openssl") else "--version")
run("estaticas", "bash", "tests/static-checks.sh")
run("local", "python3", "tests/test_local.py")
run("node-test", "node", "--test", "tests/node.test.js")
run("unidades", "systemd-analyze", "verify", "config/systemd/p4-backup.service",
    "config/systemd/p4-backup.timer")
run("servicio", "systemctl", "show", "openbao.service", "-p", "ActiveState", "-p", "Restart",
    "-p", "NRestarts", "-p", "ControlGroup", "-p", "MemoryCurrent", "-p", "CPUUsageNSec")
run("activo", "systemctl", "is-active", "openbao.service")
flags = ["--require-limits"] if args.require_limits else []
run("cgroups", "python3", "scripts/check-cgroups.py", *flags)
diagnostic = json.loads((out/"cgroups.txt").read_text())
summary["advertencias"] = diagnostic["advertencias"]
save()
for warning in summary["advertencias"]:
    print("[ADVERTENCIA] cgroups:", warning, flush=True)
run("https", "bash", "tests/test-access.sh")
samples = [json.loads(line) for line in (out/"https.txt").read_text().splitlines()
           if line.startswith('{"group":')]
expected = {(name, count) for name in ("g1-control-financiero", "g12-lexflow")
            for count in (0, 1, 5, 10, 20)}
if (len(samples) != 10 or {(r["group"], r["concurrency"]) for r in samples} != expected
        or any(row["errors"] or row["requests"] != (120 if row["concurrency"] else 0) for row in samples)):
    sys.exit("Mediciones incompletas")
(out/"rendimiento.json").write_text(json.dumps(samples, indent=2) + "\n")
run("http-local", "bash", "tests/sandbox-test.sh")
summary["resultado"] = "APROBADO_CON_ADVERTENCIAS" if summary["advertencias"] else "APROBADO"
save()
print("Validacion completa:", summary["resultado"], out)
