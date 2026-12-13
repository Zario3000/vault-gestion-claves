"""Valida material TLS y genera el perfil de una VM sin modificar el servicio."""
import argparse
import ipaddress
from pathlib import Path
import subprocess
import os


def private_ip(value):
    ip = ipaddress.IPv4Address(value)
    if not any(ip in ipaddress.ip_network(net) for net in
               ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
        raise ValueError("Solo direcciones IPv4 RFC1918")
    return str(ip)


def render(ip):
    ip = private_ip(ip)
    source = Path(__file__).resolve().parents[1] / "config/openbao.server.hcl"
    text = source.read_text(encoding="utf8")
    text = "\n".join(line for line in text.splitlines() if not line.startswith("#"))
    if text.count("127.0.0.1:8200") != 2 or text.count("127.0.0.1:8201") != 2:
        raise ValueError("Revisar plantilla local")
    return text.replace("127.0.0.1:8200", ip + ":8200").strip() + "\n"


def tls_check(ip, ca, cert, key):
    def openssl(*args):
        return subprocess.check_output(["openssl", *args], stderr=subprocess.DEVNULL)
    if os.name == "posix" and key.stat().st_mode & 0o077:
        raise ValueError("La clave debe tener permisos 0600")
    openssl("verify", "-CAfile", ca, "-purpose", "sslserver", "-verify_ip", ip, cert)
    openssl("x509", "-in", cert, "-checkend", "86400", "-noout")
    public = openssl("x509", "-in", cert, "-pubkey", "-noout")
    if public != openssl("pkey", "-in", key, "-passin", "pass:", "-pubout"):
        raise ValueError("Clave y certificado no coinciden")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("ip", type=private_ip)
    parser.add_argument("--ca", type=Path, required=True)
    parser.add_argument("--cert", type=Path, required=True)
    parser.add_argument("--key", type=Path, required=True)
    args = parser.parse_args()
    tls_check(args.ip, args.ca, args.cert, args.key)
    print(render(args.ip), end="")
