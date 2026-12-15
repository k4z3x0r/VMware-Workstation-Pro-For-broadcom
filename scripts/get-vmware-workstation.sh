#!/usr/bin/env bash
#
# Tải VMware Workstation Pro / VMware Fusion từ mirror Archive.org
# (vĩnh viễn, không cần tài khoản) và kiểm tra MD5 cùng SHA-256 khi có mã tham chiếu.
#
# Cách dùng:
#   ./get-vmware-workstation.sh                           # menu tương tác (Linux)
#   ./get-vmware-workstation.sh --list                    # liệt kê phiên bản Linux
#   ./get-vmware-workstation.sh --platform macos --list   # liệt kê phiên bản macOS Fusion
#   ./get-vmware-workstation.sh --platform windows --list # liệt kê phiên bản Windows
#   ./get-vmware-workstation.sh --version 26H1u1         # tải thẳng bản 26H1u1
#   ./get-vmware-workstation.sh --out ~/Downloads --version 17.6.4
#
set -euo pipefail

ITEMS=("vmwareworkstationarchive" "vmware-workstation-pro_26h1")

VERSION=""
OUTDIR="${PWD}"
LIST_ONLY=0
SHA256=""
VERIFY_ONLY=""

# Tự động nhận diện hệ điều hành mặc định (macOS -> macos, Linux -> linux)
if [[ "$(uname -s)" == "Darwin" ]]; then
    PLATFORM="macos"
else
    PLATFORM="linux"
fi

usage() {
    sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --platform|-p) PLATFORM="${2:-}"; shift 2 ;;
        --version|-v)  VERSION="${2:-}"; shift 2 ;;
        --out|-o)      OUTDIR="${2:-}"; shift 2 ;;
        --sha256) SHA256="${2:?Thiếu mã SHA-256}"; shift 2 ;;
        --verify-only) VERIFY_ONLY="${2:?Thiếu đường dẫn}"; shift 2 ;;
        --list|-l)     LIST_ONLY=1; shift ;;
        --help|-h)     usage ;;
        *) echo "Tham số không hợp lệ: $1" >&2; exit 1 ;;
    esac
done

verify_sha256() {
    local file="$1" required="$2" leaf="${1##*/}" expected="$SHA256" actual line key name
    local manifest
    manifest="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/SHA256SUMS"
    expected="$(printf '%s' "$expected" | tr 'A-F' 'a-f')"
    if [[ -f "$manifest" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            line="${line%$'\r'}"
            [[ "$line" =~ ^([0-9a-fA-F]{64})[[:space:]][[:space:]](.+)$ ]] || { echo "SHA256SUMS sai định dạng" >&2; return 1; }
            key="${BASH_REMATCH[1]}"
            name="${BASH_REMATCH[2]}"
            if [[ "$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')" == "$(printf '%s' "$leaf" | tr '[:upper:]' '[:lower:]')" ]]; then
                key="$(printf '%s' "$key" | tr 'A-F' 'a-f')"
                [[ -z "$expected" || "$key" == "$expected" ]] || { echo "Hai mã SHA-256 không khớp" >&2; return 1; }
                expected="$key"
            fi
        done < "$manifest"
    fi
    if [[ -z "$expected" ]]; then
        [[ "$required" == no ]] || { echo "Thiếu mã SHA-256 tham chiếu" >&2; return 1; }
        echo "Thiếu mã SHA-256 tham chiếu. Chỉ kiểm tra MD5." >&2
        return 0
    fi
    [[ "$expected" =~ ^[a-f0-9]{64}$ ]] || { echo "SHA-256 sai định dạng" >&2; return 1; }
    if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum < "$file" | awk '{print $1}')"
    else
        actual="$(shasum -a 256 < "$file" | awk '{print $1}')"
    fi
    [[ "$actual" == "$expected" ]] || { echo "SHA-256 không khớp cho $leaf" >&2; return 1; }
    echo "SHA-256 OK: $actual"
}

if [[ -n "$VERIFY_ONLY" ]]; then
    verify_sha256 "$VERIFY_ONLY" yes
    exit 0
fi

command -v curl >/dev/null 2>&1 || { echo "Cần cài 'curl'." >&2; exit 1; }

# Chuẩn hoá platform
PLATFORM="$(echo "$PLATFORM" | tr '[:upper:]' '[:lower:]')"
case "$PLATFORM" in
    linux)                   PLAT_LABEL="Linux" ;;
    windows|win)             PLAT_LABEL="Windows"; PLATFORM="windows" ;;
    macos|darwin|fusion|mac) PLAT_LABEL="macOS"; PLATFORM="macos" ;;
    *) echo "Platform không hợp lệ: $PLATFORM (hỗ trợ: linux, windows, macos)" >&2; exit 1 ;;
esac

# --- Lấy catalog: in ra các dòng "url<TAB>md5<TAB>size<TAB>ver<TAB>leaf" sắp xếp mới nhất lên đầu ---
fetch_catalog() {
    local py_bin=""
    if command -v python3 >/dev/null 2>&1 && python3 --version >/dev/null 2>&1; then
        py_bin="python3"
    elif command -v python >/dev/null 2>&1 && python --version >/dev/null 2>&1; then
        py_bin="python"
    fi

    if [[ -n "$py_bin" ]]; then
        "$py_bin" - "$PLATFORM" <<'PYEOF'
import sys, json, re, urllib.request

platform = sys.argv[1].lower()
items = ["vmwareworkstationarchive", "vmware-workstation-pro_26h1"]

seen = set()
catalog = []

for item in items:
    url = f"https://archive.org/metadata/{item}"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=30) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="ignore"))
            for f in data.get("files", []):
                name = f.get("name", "")
                if platform == "linux":
                    if not (name.endswith(".bundle") and "orkstation" in name and ("Linux/" in name or item == "vmware-workstation-pro_26h1")):
                        continue
                elif platform == "windows":
                    if not (name.endswith(".exe") and "orkstation" in name and "Linux/" not in name):
                        continue
                elif platform in ("macos", "darwin", "fusion"):
                    if not (name.endswith(".dmg") and "Fusion/" in name):
                        continue

                leaf = name.split("/")[-1]
                if leaf in seen:
                    continue
                seen.add(leaf)

                m_h = re.search(r"-(\d{2}H\d(?:u\d)?)-", leaf)
                m_v = re.search(r"-(\d+\.\d+\.\d+)-", leaf)
                if m_h:
                    ver = m_h.group(1)
                    sort_key = (3, ver)
                elif m_v:
                    ver = m_v.group(1)
                    try:
                        parts = [int(x) for x in ver.split(".")]
                    except Exception:
                        parts = [0, 0, 0]
                    sort_key = (2, parts)
                else:
                    ver = leaf
                    sort_key = (1, [0])

                dl_url = f"https://archive.org/download/{item}/{name}"
                catalog.append((sort_key, dl_url, f.get("md5", ""), str(f.get("size", "0")), ver, leaf))
    except Exception:
        pass

catalog.sort(key=lambda x: x[0], reverse=True)
for _, dl_url, md5, size, ver, leaf in catalog:
    print(f"{dl_url}\t{md5}\t{size}\t{ver}\t{leaf}")
PYEOF
    elif command -v jq >/dev/null 2>&1; then
        local tmp_json
        tmp_json="$(mktemp 2>/dev/null || echo "/tmp/archive_meta_$$.json")"
        trap 'rm -f "$tmp_json"' RETURN
        curl -fsSL "https://archive.org/metadata/vmwareworkstationarchive" -o "$tmp_json"
        jq -r --arg p "$PLATFORM" '
            .files[]
            | select(
                if $p == "linux" then (.name | test("\\.bundle$") and test("orkstation") and test("(^|/)Linux/"))
                elif $p == "windows" then (.name | test("\\.exe$") and test("orkstation") and (test("(^|/)Linux/") | not))
                else (.name | test("\\.dmg$") and test("(^|/)Fusion/")) end
            )
            | [("https://archive.org/download/vmwareworkstationarchive/" + .name), .md5, (.size|tostring), (.name | split("/")[-1]), (.name | split("/")[-1])] | @tsv' "$tmp_json"
    else
        echo "Cần 'python3', 'python' hoặc 'jq' để phân tích metadata." >&2
        exit 1
    fi
}

echo "Đang lấy danh sách $PLAT_LABEL từ Archive.org..." >&2
LINES=()
while IFS= read -r row; do LINES+=("$row"); done < <(fetch_catalog)
[[ ${#LINES[@]} -gt 0 ]] || { echo "Không tìm thấy phiên bản nào cho $PLAT_LABEL." >&2; exit 1; }

# Mảng song song
declare -a P_URL P_MD5 P_SIZE P_VER P_LEAF
for line in "${LINES[@]}"; do
    IFS=$'\t' read -r url md5 size ver leaf <<<"$line"
    P_URL+=("$url"); P_MD5+=("$md5"); P_SIZE+=("$size")
    P_VER+=("$ver"); P_LEAF+=("$leaf")
done

human_mb() { awk "BEGIN{ printf \"%.2f\", ${1:-0}/1048576 }"; }

if [[ $LIST_ONLY -eq 1 ]]; then
    echo
    echo "Các phiên bản $PLAT_LABEL có sẵn:"
    for i in "${!P_VER[@]}"; do
        printf '%3d. %-10s %8s MB  %s\n' "$((i+1))" "${P_VER[$i]}" "$(human_mb "${P_SIZE[$i]}")" "${P_LEAF[$i]}"
    done
    exit 0
fi

idx=-1
if [[ -n "$VERSION" ]]; then
    for i in "${!P_VER[@]}"; do
        if [[ "${P_VER[$i],,}" == "${VERSION,,}" ]]; then idx=$i; break; fi
    done
    if [[ $idx -lt 0 ]]; then
        echo "Không tìm thấy phiên bản '$VERSION'. Dùng --list để xem danh sách." >&2
        exit 1
    fi
else
    echo
    echo "Các phiên bản $PLAT_LABEL có sẵn:"
    for i in "${!P_VER[@]}"; do
        printf '%3d. %-10s %8s MB  %s\n' "$((i+1))" "${P_VER[$i]}" "$(human_mb "${P_SIZE[$i]}")" "${P_LEAF[$i]}"
    done
    echo
    read -rp "Chọn số (1-${#P_VER[@]}, mặc định 1): " choice
    choice="${choice:-1}"
    [[ "$choice" =~ ^[0-9]+$ ]] && (( choice>=1 && choice<=${#P_VER[@]} )) || { echo "Lựa chọn không hợp lệ." >&2; exit 1; }
    idx=$((choice-1))
fi

URL="${P_URL[$idx]}"
mkdir -p "$OUTDIR"
OUT="${OUTDIR%/}/${P_LEAF[$idx]}"

echo
echo "Phiên bản : ${P_VER[$idx]} ($PLAT_LABEL)"
echo "File      : ${P_LEAF[$idx]}  [$(human_mb "${P_SIZE[$idx]}") MB]"
echo "Nguồn     : $URL"
echo "Lưu vào   : $OUT"
echo
curl -L --fail --progress-bar --continue-at - --output "$OUT" "$URL"

echo
verify_sha256 "$OUT" no
echo "Đang kiểm tra MD5..."
if command -v md5sum >/dev/null 2>&1; then
    ACTUAL="$(md5sum "$OUT" | awk '{print $1}')"
else
    ACTUAL="$(md5 -q "$OUT")"   # macOS
fi
EXPECT="$(echo "${P_MD5[$idx]}" | tr 'A-Z' 'a-z')"
ACTUAL="$(echo "$ACTUAL" | tr 'A-Z' 'a-z')"

if [[ "$ACTUAL" == "$EXPECT" ]]; then
    echo "✅ MD5 OK: $ACTUAL"
else
    echo "❌ MD5 KHÔNG KHỚP!"
    echo "   Mong đợi: $EXPECT"
    echo "   Thực tế : $ACTUAL"
    echo "File có thể bị hỏng — hãy tải lại." >&2
    exit 1
fi

echo
echo "Hoàn tất. File tại: $OUT"
