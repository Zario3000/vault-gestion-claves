"""Comprobaciones adicionales dentro de un sandbox recien inicializado."""
import os
import sys
import urllib.error
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "examples/python"))
from openbao_client import OpenBaoClient

groups = ("g1-control-financiero", "g12-lexflow")


def check(ok, label):
    if not ok:
        sys.exit("FALLA: " + label)
    print("OK:", label)


def denied(fn, status=403):
    try:
        fn()
    except urllib.error.HTTPError as exc:
        return exc.code == status
    return False


def run():
    addr = os.environ["BAO_ADDR"]
    if os.environ.get("BAO_TEST_ISOLATED") != "1" or addr not in (
            "https://127.0.0.1:18200", "http://127.0.0.1:18200"):
        sys.exit("Se requiere sandbox")
    api = OpenBaoClient(addr, "", "", "secret/data/" + groups[0], os.getenv("BAO_CACERT"))
    root = os.environ["BAO_TOKEN"]
    def admin(path, data=None):
        return api._request("GET" if data is None else "POST", path, data, root)
    backup = admin("auth/token/create", {"policies": ["backup-raft"], "ttl": "5m"})["auth"]["client_token"]
    try:
        check(denied(lambda: api._request("GET", api.prefix + "/app", token=backup)), "backup sin KV")
        check(denied(lambda: api._request("POST", "transit/encrypt/" + groups[0],
                                          {"plaintext": "YWJj"}, backup)), "backup sin Transit")
    finally:
        api._request("POST", "auth/token/revoke-self", {}, backup)
    rotate = admin("auth/token/create", {"policies": ["transit-rotacion"], "ttl": "5m"})["auth"]["client_token"]
    try:
        for group, other in (groups, groups[::-1]):
            role = "auth/approle/role/" + group
            key = "transit/keys/" + group
            check(admin(key)["data"]["latest_version"] == 1, group + " setup idempotente")
            rid = admin(role + "/role-id")["data"]["role_id"]
            sid = admin(role + "/secret-id", {"num_uses": 1, "ttl": "5m"})["data"]["secret_id"]
            app = OpenBaoClient(addr, rid, sid, "secret/data/" + group, os.getenv("BAO_CACERT"))
            try:
                old = app.encrypt("demo-1")
                check(app.decrypt(old) == "demo-1", group + " ida y vuelta")
                for path, data in [
                    ("transit/encrypt/" + other, {"plaintext": "YWJj"}),
                    ("transit/decrypt/" + other, {"ciphertext": old}),
                    (key + "/rotate", {}), (key, None), (key + "/config", {}),
                    ("transit/export/encryption-key/" + group, None),
                ]:
                    method = "GET" if data is None else "POST"
                    check(denied(lambda: app._request(method, path, data, app.token)), group + " denegado " + path)
                check(denied(lambda: api._request("GET", app.prefix + "/app", token=rotate)), "rotador sin KV")
                check(denied(lambda: api._request("POST", "transit/decrypt/" + group,
                                                   {"ciphertext": old}, rotate)), "rotador sin descifrado")
                api._request("POST", key + "/rotate", {}, rotate)
                new = app.encrypt("demo-2")
                check(admin(key)["data"]["latest_version"] == 2 and app.decrypt(old) == "demo-1"
                      and app.decrypt(new) == "demo-2", group + " rotacion y compatibilidad")
                check(denied(lambda: admin("transit/decrypt/" + other, {"ciphertext": old}), 400),
                      "otra clave no puede descifrar")
                token = app.token
                app.refresh = 0
                check(app.read_secret("app") and app.token == token, group + " renovacion real")
            finally:
                app.close()
    finally:
        api._request("POST", "auth/token/revoke-self", {}, rotate)


if __name__ == "__main__":
    run()
