"""Comprobar la forma completa de las ACL simples de cada aplicacion."""
import json
import re
import sys
from pathlib import Path

app = sys.argv[1]
text = Path(f"policies/{app}.hcl").read_text(encoding="utf8")
text = re.sub(r"(?m)^\s*#.*$", "", text)
entry = re.compile(r'path\s+"([^"]+)"\s*\{\s*capabilities\s*=\s*(\[[^\]]+\])\s*\}')
expected = {
    f"secret/data/{app}/*": ["read"],
    f"secret/metadata/{app}/*": ["read", "list"],
    f"transit/encrypt/{app}": ["update"],
    f"transit/decrypt/{app}": ["update"],
}
entries = entry.findall(text)
if (entry.sub("", text).strip() or len(entries) != len(expected)
        or {k: json.loads(v) for k, v in entries} != expected):
    sys.exit("ACL inesperada")
