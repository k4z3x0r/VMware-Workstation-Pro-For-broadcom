"""Tính SHA-256 trực tiếp trên luồng dữ liệu. Không lưu hay chạy bộ cài."""
import hashlib
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
LIMIT = 800 * 1024 * 1024


def verify(version):
    pins = (ROOT / "scripts/SHA256SUMS").read_text().splitlines()
    [(expected, name)] = [line.split("  ") for line in pins
                          if line.endswith(".exe") and f"-{version}-" in line]
    if not re.fullmatch(r"VMware-workstation-full-17[.][05][.][012]-[0-9]+[.]exe", name):
        raise ValueError(name)
    url = "https://archive.org/download/vmwareworkstationarchive/17.x/" + name
    if url + ")" not in (ROOT / "README.md").read_text(encoding="utf-8"):
        raise ValueError("Liên kết đã thay đổi")
    digest = hashlib.sha256()
    size = 0
    with subprocess.Popen(["curl", "-fsSL", "--proto", "=https", "--proto-redir", "=https",
                           "--connect-timeout", "30", "--max-time", "1200",
                           "--max-filesize", str(LIMIT), url], stdout=subprocess.PIPE) as proc:
        while block := proc.stdout.read(1024 * 1024):
            size += len(block)
            if size > LIMIT:
                proc.kill()
                raise ValueError("Vượt giới hạn kích thước")
            digest.update(block)
        if proc.wait():
            raise RuntimeError("Không nhận đủ tệp")
    print(name, size, digest.hexdigest())
    if not size or digest.hexdigest() != expected:
        raise ValueError("SHA-256 không khớp")


if __name__ == "__main__":
    verify(sys.argv[1])
