"""Pruebas locales sin credenciales reales ni llamadas a la boveda instalada."""
import concurrent.futures
import os
from pathlib import Path
import runpy
import json
import re
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "examples/python"))
from openbao_client import OpenBaoClient

private = runpy.run_path(str(ROOT / "scripts/private-profile.py"))
inspect = runpy.run_path(str(ROOT / "scripts/check-cgroups.py"))["inspect"]


class Local(unittest.TestCase):
    def test_operator_contracts(self):
        def policy(name):
            text = (ROOT / "policies" / (name + ".hcl")).read_text()
            entries = re.findall(r'path\s+"([^"]+)"\s*\{\s*capabilities\s*=\s*(\[[^\]]+\])\s*\}', text)
            return {path: json.loads(caps) for path, caps in entries}
        self.assertEqual(policy("backup-raft"), {"sys/storage/raft/snapshot": ["read"]})
        expected = {}
        for group in ("g1-control-financiero", "g12-lexflow"):
            expected["transit/keys/"+group] = ["read"]
            expected["transit/keys/"+group+"/rotate"] = ["update"]
        self.assertEqual(policy("transit-rotacion"), expected)
        unit = (ROOT / "config/systemd/p4-backup.service").read_text()
        self.assertIn("LoadCredential=approle.env:", unit)
        self.assertNotIn("BAO_TOKEN=", unit)
        self.assertIn("User=p4-backup", unit)
        self.assertIn("backup.sh --scheduled", unit)
        self.assertIn("Persistent=true", (ROOT / "config/systemd/p4-backup.timer").read_text())
        limits = (ROOT / "config/systemd/20-resources.conf").read_text()
        for setting in ("MemoryMax=512M", "CPUQuota=100%", "MemoryHigh=384M", "MemorySwapMax=0"):
            self.assertIn(setting, limits)

    def test_astro_boundary(self):
        server = (ROOT / "examples/astro/openbao.server.mjs").read_text()
        endpoint = (ROOT / "examples/astro/ready.js").read_text()
        self.assertIn("astro:env/server", server)
        self.assertIn("import.meta.env.SSR", server)
        self.assertNotIn("PUBLIC_", server + endpoint)
        self.assertIn("prerender = false", endpoint)
        self.assertIn("Response(null,", endpoint)

    def test_profile(self):
        render = private["render"]
        for ip in ("0.0.0.0", "127.0.0.1", "8.8.8.8", "169.254.1.2", "172.32.0.1"):
            with self.assertRaises(ValueError):
                render(ip)
        for ip in ("192.168.20.10", "172.16.0.2", "10.0.0.2"):
            config = render(ip)
            self.assertIn(f"https://{ip}:8200", config)
            self.assertEqual(config.count("127.0.0.1:8201"), 2)
            self.assertNotIn("tls_disable", config)

    def test_tls(self):
        with tempfile.TemporaryDirectory() as tmp:
            key, cert = Path(tmp)/"test.key", Path(tmp)/"test.crt"
            ip = "192.168.20.10"
            subprocess.run(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt",
                            "ec_paramgen_curve:prime256v1", "-nodes", "-days", "2",
                            "-subj", "/CN=p4", "-addext", "subjectAltName=IP:"+ip,
                            "-keyout", key, "-out", cert], check=True, stderr=subprocess.DEVNULL)
            if os.name == "posix":
                key.chmod(0o600)
            private["tls_check"](ip, cert, cert, key)
            with self.assertRaises(subprocess.CalledProcessError):
                private["tls_check"]("192.168.20.11", cert, cert, key)

    def cgroup(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        path = root / "system.slice" / "openbao.service"
        path.mkdir(parents=True)
        (root/"cgroup.controllers").write_text("cpu memory io")
        (path.parent/"cgroup.subtree_control").write_text("cpu memory")
        (path/"cgroup.controllers").write_text("cpu memory")
        for name, value in {"cpu.max": "100000 100000", "cpu.stat": "usage_usec 456",
                            "memory.current": "4096", "memory.high": str(384*1024**2),
                            "memory.max": str(512*1024**2), "memory.swap.max": "0",
                            "memory.events": "oom 0"}.items():
            (path/name).write_text(value)
        return root, path

    def test_cgroup(self):
        root, path = self.cgroup()
        self.assertEqual(inspect(path, True, root=root)["advertencias"], [])
        for name, value in (("cpu.max", "max 100000"), ("memory.max", "max"),
                            ("memory.high", "max"), ("memory.swap.max", "max")):
            with self.subTest(name=name):
                old = (path/name).read_text()
                (path/name).write_text(value)
                with self.assertRaisesRegex(ValueError, name):
                    inspect(path, True, root=root)
                (path/name).write_text(old)

    def test_cpu_not_enabled(self):
        root, path = self.cgroup()
        (path.parent/"cgroup.subtree_control").write_text("memory")
        (path/"cgroup.controllers").write_text("memory")
        (path/"cpu.max").unlink()
        result = inspect(path, root=root)
        self.assertIsNone(result["cpu.max"])
        self.assertEqual(result["cpu.stat"], "usage_usec 456")
        self.assertIn("cpu no habilitado", result["advertencias"][0])
        (root/"cgroup.controllers").write_text("memory")
        self.assertIn("cpu no disponible", inspect(path, root=root)["advertencias"][0])
        with self.assertRaisesRegex(ValueError, "cpu.max"):
            inspect(path, True, root=root)

    def test_missing_swap(self):
        root, path = self.cgroup()
        (path/"memory.swap.max").unlink()
        self.assertTrue(inspect(path, root=root)["advertencias"])
        with self.assertRaisesRegex(ValueError, "memory.swap.max"):
            inspect(path, True, root=root)

    def test_cgroup_errors(self):
        for name in ("cpu.max", "cpu.stat", "memory.current", "memory.events", "memory.high",
                     "memory.max", "cgroup.controllers"):
            with self.subTest(name=name):
                root, path = self.cgroup()
                (path/name).unlink()
                with self.assertRaises((ValueError, FileNotFoundError)):
                    inspect(path, root=root)
        root, path = self.cgroup()
        (path/"cpu.max").write_text("0 0")
        with self.assertRaises(ValueError):
            inspect(path, root=root)
        with self.assertRaises(ValueError):
            inspect(root, root=root)
        with patch.object(Path, "read_text", side_effect=PermissionError):
            with self.assertRaises(PermissionError):
                inspect(path, root=root)

    def test_client(self):
        client = OpenBaoClient("https://example.invalid", "demo", "demo", "secret/data/g12-lexflow")
        events = []
        def reply(method, path, body=None, token=None):
            if path.startswith("auth/"):
                events.append(path)
                time.sleep(.02)
                return {"auth":{"client_token":"demo","lease_duration":3600,"renewable":True}}
            return {"data":{"data":{"demo":True}}}
        with patch.object(client, "_request", reply):
            with concurrent.futures.ThreadPoolExecutor(20) as pool:
                for _ in range(2):
                    client.refresh = 0
                    self.assertTrue(all(pool.map(client.read_secret, ["app"] * 20)))
            self.assertEqual(events, ["auth/approle/login", "auth/token/renew-self"])
            with self.assertRaises(ValueError):
                client.read_secret("../otro")
            client.close()
            self.assertEqual(events[-1], "auth/token/revoke-self")


if __name__ == "__main__":
    unittest.main(verbosity=2)
