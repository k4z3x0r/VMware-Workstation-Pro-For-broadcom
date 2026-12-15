"""Đối chiếu đường dẫn trong README với danh mục tệp, không tải bộ cài."""
from pathlib import Path
import json
import re
import subprocess
from urllib.parse import unquote

root = Path(__file__).resolve().parents[1]
text = (root / "README.md").read_text(encoding="utf-8")
links = set(re.findall(r"https://archive\.org/download/([^/]+)/([^\s)]+\.(?:exe|bundle|dmg))", text))
pins = {row.split("  ")[1] for row in (root / "scripts/SHA256SUMS").read_text().splitlines()}
assert pins and pins <= {unquote(path).split("/")[-1] for _, path in links}, "Thiếu liên kết tải"
missing = []
for collection in sorted({item for item, _ in links}):
    if not re.fullmatch(r"[\w.-]+", collection):
        raise ValueError(collection)
    raw = subprocess.check_output(["curl", "-fsSL", "--retry", "3", "--max-time", "60",
                                   "https://archive.org/metadata/" + collection])
    files = {entry["name"] for entry in json.loads(raw)["files"] if int(entry.get("size", 0)) > 0}
    missing.extend(path for item, path in links if item == collection and unquote(path) not in files)
if missing:
    raise SystemExit(f"Không tìm thấy trong danh mục: {sorted(missing)}")
print(f"Đã đối chiếu {len(links)} liên kết và {len(pins)} tên tệp có SHA-256.")
