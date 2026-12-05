"""Require the complete audited Solidity source snapshot, including its file set."""
from hashlib import sha256
from pathlib import Path

digest = sha256()
for path in sorted(Path("solidity/contracts").rglob("*.sol")):
    digest.update(path.as_posix().encode() + b"\0")
    digest.update(sha256(path.read_bytes()).digest())
print(digest.hexdigest())
