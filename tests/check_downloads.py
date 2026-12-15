import hashlib
import os
import re
from pathlib import Path
import shutil
import subprocess
import tempfile

base = Path(__file__).resolve().parents[1]
pins = (base / "scripts/SHA256SUMS").read_text().splitlines()
readme = (base / "README.md").read_text(encoding="utf8")
assert len(pins) >= 25 and len({pin.split("  ")[1].casefold() for pin in pins}) == len(pins)
for pin in pins:
    digest, filename = pin.split("  ")
    assert re.fullmatch("[0-9a-f]{64}", digest)
    matches = [line for line in readme.splitlines() if f"`{digest}`" in line]
    assert len(matches) == 1, filename
    if "**SHA-256**" in matches[0]:
        table = readme.split(matches[0])[0].rstrip().split("\n\n")[-1]
        assert re.findall(r"\*\*Tên file\*\*\s*\|\s*`([^`]+)`", table) == [filename], filename
    else:
        assert f"| `{filename}` | `{digest}` |" in matches[0], filename

bash = r"C:/Program Files/Git/bin/bash.exe" if os.name == "nt" else "bash"
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    file = root / "installer test.bin"
    digest = hashlib.sha256(b"abc").hexdigest()
    for exe, name, arg, opt in (
        ([bash], "get-vmware-workstation.sh", "--verify-only", "--sha256"),
        (["pwsh", "-NoProfile", "-File"], "Get-VMwareWorkstation.ps1", "-VerifyOnly", "-Sha256"),
    ):
        shutil.copyfile(base / "scripts" / name, root / name)
        def check(data, pins, extra, ok):
            file.write_bytes(data)
            (root / "SHA256SUMS").write_text(pins, encoding="utf8")
            result = subprocess.run([*exe, name, arg, file.name, *extra], cwd=root, capture_output=True, timeout=30)
            assert (result.returncode == 0) == ok, (name, result.stderr, result.stdout)
            if ok:
                assert digest.encode() in result.stdout.lower()
        row = f"{digest}  {file.name}\n"
        check(b"abc", row, [], True)
        check(b"abd", row, [], False)
        check(b"abc", "", [], False)
        check(b"abc", "", [opt, digest.upper()], True)
        check(b"abc", row, [opt, "0"*64], False)
        check(b"abc", "bad\n", [], False)
        print(name, "6/6")
