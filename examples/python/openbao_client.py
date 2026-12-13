"""Cliente AppRole de servidor. Solo usa la biblioteca estandar."""
import base64
import json
import os
import re
import ssl
import sys
import threading
import time
import urllib.error
import urllib.request


def load_env_file(path):
    with open(path, encoding="utf-8") as fh:
        return dict(line.strip().split("=", 1) for line in fh
                    if "=" in line and not line.lstrip().startswith("#"))


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class OpenBaoClient:
    def __init__(self, addr, role_id, secret_id, secret_prefix, cacert=None):
        self.addr = addr.rstrip("/")
        if not re.fullmatch(r"https://[a-zA-Z0-9.-]+(:\d+)?|http://127\.0\.0\.1:(8200|18200)", self.addr):
            raise ValueError("Direccion no permitida")
        if secret_prefix not in ("secret/data/g1-control-financiero", "secret/data/g12-lexflow"):
            raise ValueError("Grupo no permitido")
        self.role_id, self.secret_id = role_id, secret_id
        self.prefix = secret_prefix
        self.key = secret_prefix.split("/")[-1]
        self.lock = threading.RLock()
        self.token = None
        self.refresh = self.expiry = 0
        self.renewable = False
        self.opener = urllib.request.build_opener(
            NoRedirect(), urllib.request.ProxyHandler({}),
            urllib.request.HTTPSHandler(context=ssl.create_default_context(cafile=cacert)))

    def _request(self, method, path, body=None, token=None):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(f"{self.addr}/v1/{path}", data=data, method=method,
                                     headers={"Content-Type": "application/json"})
        if token:
            req.add_header("X-Vault-Token", token)
        for attempt in range(3):
            try:
                with self.opener.open(req, timeout=10) as resp:
                    return {} if resp.status == 204 else json.load(resp)
            except urllib.error.HTTPError as error:
                if method != "GET" or attempt == 2 or error.code not in (429, 502, 503, 504):
                    raise
            except (urllib.error.URLError, TimeoutError):
                if method != "GET" or attempt == 2:
                    raise
            time.sleep(0.1 * 2**attempt)

    def login(self):
        with self.lock:
            now = time.monotonic()
            if self.token and now < self.refresh:
                return
            auth = None
            if self.token and self.renewable and now < self.expiry:
                try:
                    auth = self._request("POST", "auth/token/renew-self", {}, self.token)["auth"]
                except urllib.error.HTTPError as error:
                    if error.code not in (400, 403):
                        raise
            if not auth:
                auth = self._request("POST", "auth/approle/login", {
                    "role_id": self.role_id, "secret_id": self.secret_id})["auth"]
            ttl = auth["lease_duration"]
            if ttl <= 0 or not auth["client_token"]:
                raise ValueError("Token invalido")
            self.token = auth["client_token"]
            self.refresh, self.expiry = now + 0.8 * ttl, now + ttl
            self.renewable = auth.get("renewable", False)

    def _use(self, path, body=None):
        with self.lock:
            self.login()
            token = self.token
        try:
            return self._request("GET" if body is None else "POST", path, body, token)["data"]
        except urllib.error.HTTPError as error:
            if error.code == 403:
                try:
                    self._request("GET", "auth/token/lookup-self", token=token)
                except urllib.error.HTTPError as lookup:
                    if lookup.code == 403:
                        with self.lock:
                            if self.token == token:
                                self.token = None
                raise PermissionError("Acceso denegado") from None
            raise

    def read_secret(self, name):
        if not re.fullmatch(r"[a-zA-Z0-9_-]+", name):
            raise ValueError("Nombre invalido")
        return self._use(f"{self.prefix}/{name}")["data"]

    def encrypt(self, value):
        text = base64.b64encode(value.encode()).decode()
        return self._use(f"transit/encrypt/{self.key}", {"plaintext": text})["ciphertext"]

    def decrypt(self, ciphertext):
        text = self._use(f"transit/decrypt/{self.key}", {"ciphertext": ciphertext})["plaintext"]
        return base64.b64decode(text, validate=True).decode()

    def close(self):
        with self.lock:
            token, self.token = self.token, None
            if token:
                self._request("POST", "auth/token/revoke-self", {}, token)


def from_file(path):
    env = load_env_file(os.path.expanduser(path))
    return OpenBaoClient(env["BAO_ADDR"], env["BAO_ROLE_ID"], env["BAO_SECRET_ID"],
                         env["BAO_SECRET_PREFIX"], env.get("BAO_CACERT"))


def main():
    client = from_file(sys.argv[1])
    try:
        if not client.read_secret(sys.argv[2] if len(sys.argv) > 2 else "database"):
            raise ValueError()
        if client.decrypt(client.encrypt("demo")) != "demo":
            raise ValueError()
        print("Python: KV y Transit correctos")
    finally:
        client.close()


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.exit("Fallo del cliente Python")
