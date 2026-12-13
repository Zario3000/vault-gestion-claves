#!/usr/bin/env python3
"""Cliente minimo de OpenBao por API HTTP (solo biblioteca estandar).

Muestra el patron que debe seguir un sistema (G1: puerto 3001, G12: puerto
3012) al arrancar: login con AppRole, leer sus secretos y renovar el token.

Uso de demostracion (no imprime valores, solo nombres de campos):
    python3 openbao_client.py ~/.config/vault-gestion-claves/g1-control-financiero.env database

El archivo de credenciales lo genera scripts/approle-credentials.sh.
"""
import json
import os
import ssl
import sys
import time
import urllib.error
import urllib.request


def load_env_file(path):
    env = {}
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                env[k.strip()] = v.strip()
    return env


class OpenBaoClient:
    def __init__(self, addr, role_id, secret_id, secret_prefix, cacert=None):
        self.addr = addr.rstrip("/")
        self.role_id = role_id
        self.secret_id = secret_id
        self.prefix = secret_prefix.strip("/")
        self.ctx = ssl.create_default_context(cafile=cacert) if addr.startswith("https") else None
        self.token = None
        self.token_expires_at = 0.0

    def _request(self, method, path, body=None, auth=True):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(f"{self.addr}/v1/{path}", data=data, method=method)
        if auth:
            req.add_header("X-Vault-Token", self.token)
        with urllib.request.urlopen(req, timeout=10, context=self.ctx) as resp:
            return json.load(resp)

    def login(self):
        res = self._request(
            "POST", "auth/approle/login",
            {"role_id": self.role_id, "secret_id": self.secret_id}, auth=False,
        )["auth"]
        self.token = res["client_token"]
        # Renovar antes de que caduque (al 80 % de la vida del token)
        self.token_expires_at = time.time() + res["lease_duration"] * 0.8

    def _ensure_token(self):
        if not self.token or time.time() >= self.token_expires_at:
            self.login()  # lo mas simple y robusto: volver a autenticar

    def read_secret(self, name):
        """Devuelve el diccionario de campos de secret/<sistema>/<name> (KV v2)."""
        self._ensure_token()
        try:
            return self._request("GET", f"{self.prefix}/{name}")["data"]["data"]
        except urllib.error.HTTPError as exc:
            if exc.code == 403:
                raise PermissionError(f"Sin permiso para leer {self.prefix}/{name}") from exc
            raise


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    env = load_env_file(os.path.expanduser(sys.argv[1]))
    name = sys.argv[2] if len(sys.argv) > 2 else "database"
    client = OpenBaoClient(
        env["BAO_ADDR"], env["BAO_ROLE_ID"], env["BAO_SECRET_ID"],
        env["BAO_SECRET_PREFIX"], env.get("BAO_CACERT"),
    )
    secret = client.read_secret(name)
    print(f"Secreto '{name}' leido correctamente. Campos: {sorted(secret)}")
    # En una aplicacion real: usar secret["db_password"], etc. NUNCA imprimirlos ni registrarlos.


if __name__ == "__main__":
    main()
