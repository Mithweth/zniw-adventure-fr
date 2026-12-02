#!/usr/bin/env python
import sys
from pathlib import Path

path = Path(sys.argv[1])
data = path.read_bytes()

old = "Wybierz język polski".encode("cp1250")
new = "Choisir le français".encode("cp1250")

count = data.count(old)

assert count == 2
assert len(new) <= len(old)

data = data.replace(old, new.ljust(len(old), b"\x00"))

path.write_bytes(data)
