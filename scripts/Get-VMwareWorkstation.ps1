<#
.SYNOPSIS
    Tải VMware Workstation Pro / VMware Fusion từ mirror Archive.org (vĩnh viễn, không cần tài khoản)
    và kiểm tra SHA-256 khi có mã tham chiếu và kiểm tra MD5.

.DESCRIPTION
    Script truy vấn metadata công khai của bộ sưu tập VMware trên
    Archive.org, cho phép liệt kê / chọn phiên bản, tải về (hỗ trợ resume) và đối chiếu MD5
    với metadata để đảm bảo tính toàn vẹn của file.

.PARAMETER Version
    Phiên bản cần tải, ví dụ: "26H1u1", "26H1", "25H2u1", "17.6.4", "13.6.4".
    Nếu bỏ trống sẽ hiển thị menu tương tác chọn số.

.PARAMETER Platform
    Nền tảng cần tải: "Windows" (mặc định), "Linux", hoặc "macOS" (hoặc "Fusion").

.PARAMETER OutDir
    Thư mục lưu file tải về. Mặc định: %USERPROFILE%\Downloads

.PARAMETER List
    Chỉ liệt kê danh sách các phiên bản có sẵn rồi thoát.

.EXAMPLE
    .\Get-VMwareWorkstation.ps1
    Hiện menu tương tác chọn phiên bản Windows (mặc định bản mới nhất: 26H1u1).

.EXAMPLE
    .\Get-VMwareWorkstation.ps1 -Version 26H1u1
    Tải thẳng bản 26H1u1 cho Windows và kiểm tra MD5.

.EXAMPLE
    .\Get-VMwareWorkstation.ps1 -Platform Linux -List
    Liệt kê tất cả các bản VMware Workstation Pro cho Linux.

.EXAMPLE
    .\Get-VMwareWorkstation.ps1 -Platform macOS -List
    Liệt kê tất cả các bản VMware Fusion cho macOS.
#>
[CmdletBinding()]
param(
    [string]$Version,
    [ValidateSet('Windows', 'Linux', 'macOS', 'Fusion')]
    [string]$Platform = 'Windows',
    [string]$OutDir = (Join-Path $env:USERPROFILE 'Downloads'),
    [switch]$List,
    [string]$VerifyOnly,
    [ValidatePattern('^[0-9a-fA-F]{64}$')] [string]$Sha256
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Items = @('vmwareworkstationarchive', 'vmware-workstation-pro_26h1')

function Test-InstallerSha256 {
    param([string]$File, [switch]$Required)
    $manifest = Join-Path $PSScriptRoot 'SHA256SUMS'
    $leaf = [IO.Path]::GetFileName($File)
    $expected = $Sha256
    if (Test-Path -LiteralPath $manifest) {
        foreach ($line in Get-Content -LiteralPath $manifest) {
            if ($line -notmatch '^([a-f0-9]{64})  (.+)$') { throw 'SHA256SUMS sai định dạng' }
            if ($Matches[2] -eq $leaf) {
                if ($expected -and $expected -ne $Matches[1]) { throw 'Hai mã SHA-256 không khớp' }
                $expected = $Matches[1]
            }
        }
    }
    if (-not $expected) {
        if ($Required) { throw 'Thiếu mã SHA-256 tham chiếu' }
        Write-Warning 'Thiếu mã SHA-256 tham chiếu. Chỉ kiểm tra MD5.'
        return
    }
    $actual = (Get-FileHash -LiteralPath $File -Algorithm SHA256 -ErrorAction Stop).Hash
    if ($actual -ne $expected) { throw "SHA-256 không khớp cho $leaf" }
    Write-Host "SHA-256 OK: $actual"
}

if ($VerifyOnly) {
    Test-InstallerSha256 -File $VerifyOnly -Required
    return
}

function Get-WorkstationCatalog {
    Write-Host 'Đang lấy danh sách từ Archive.org...' -ForegroundColor DarkGray

    $isMac = $Platform -in 'macOS', 'Fusion'
    $isWin = $Platform -eq 'Windows'
    $isLin = $Platform -eq 'Linux'

    $ext = if ($isMac) { '\.dmg$' } elseif ($isWin) { '\.exe$' } else { '\.bundle$' }

    $seen = @{}
    $catalog = foreach ($item in $Items) {
        $metaUrl = "https://archive.org/metadata/$item"
        try {
            $meta = Invoke-RestMethod -Uri $metaUrl -TimeoutSec 45
        }
        catch {
            continue
        }

        foreach ($f in $meta.files) {
            if ($f.name -notmatch $ext) { continue }
            if ($isMac) {
                if ($f.name -notmatch '(^|/)Fusion/') { continue }
            }
            else {
                if ($f.name -notmatch 'orkstation') { continue }
                $isLinuxPath = ($f.name -match '(^|/)Linux/' -or $f.name -match '\.bundle$')
                if ($isLin -and -not $isLinuxPath) { continue }
                if ($isWin -and ($f.name -match '(^|/)Linux/' -or $f.name -match '\.bundle$')) { continue }
            }

            $leaf = Split-Path $f.name -Leaf
            if ($seen.ContainsKey($leaf)) { continue }
            $seen[$leaf] = $true

            $ver =
                if     ($leaf -match '-(\d{2}H\d(?:u\d)?)-')      { $matches[1] }   # 26H1u1, 26H1, 25H2u1
                elseif ($leaf -match 'full-(\d+\.\d+\.\d+)-')     { $matches[1] }   # 17.6.4
                elseif ($leaf -match '-(\d+\.\d+\.\d+)-')         { $matches[1] }   # 13.6.4, 3.2.1
                else                                              { $leaf }

            [PSCustomObject]@{
                Version  = $ver
                Platform = if ($isMac) { 'macOS' } else { $Platform }
                FileName = $leaf
                Item     = $item
                Path     = $f.name
                Url      = "https://archive.org/download/$item/$($f.name)"
                Md5      = $f.md5
                SizeMB   = if ($f.size) { [math]::Round([long]$f.size / 1MB, 2) } else { $null }
            }
        }
    }

    # Sắp xếp mới nhất lên đầu: H-versions (26H1u1, 26H1...) trước, rồi semver giảm dần.
    $catalog | Sort-Object `
        @{ Expression = { if ($_.Version -match '^\d{2}H\d') { [version]'999.0.0' }
                          else { try { [version]$_.Version } catch { [version]'0.0.0' } } }; Descending = $true }, `
        @{ Expression = { $_.Version }; Descending = $true }
}

function Invoke-Download {
    param([Parameter(Mandatory)] $Entry)

    if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
    $url     = $Entry.Url
    $outPath = Join-Path $OutDir $Entry.FileName

    Write-Host ''
    Write-Host "📦 Phiên bản : $($Entry.Version) ($($Entry.Platform))" -ForegroundColor Cyan
    Write-Host "📄 File      : $($Entry.FileName)  [$($Entry.SizeMB) MB]" -ForegroundColor Cyan
    Write-Host "🌐 Nguồn     : $url" -ForegroundColor Gray
    Write-Host "💾 Lưu vào   : $outPath" -ForegroundColor Gray
    Write-Host ''

    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        & $curl.Source --location --fail --progress-bar --continue-at - --output $outPath $url
        if ($LASTEXITCODE -ne 0) { throw "curl thất bại (exit $LASTEXITCODE)" }
    }
    else {
        Write-Host 'Không tìm thấy curl.exe — dùng Invoke-WebRequest (không có thanh tiến trình resume).' -ForegroundColor Yellow
        Invoke-WebRequest -Uri $url -OutFile $outPath -TimeoutSec 0
    }

    Write-Host "`nĐang kiểm tra MD5..." -ForegroundColor DarkGray
    Test-InstallerSha256 -File $outPath
    $actual = (Get-FileHash -LiteralPath $outPath -Algorithm MD5).Hash.ToLower()
    $expect = $Entry.Md5.ToLower()
    if ($actual -eq $expect) {
        Write-Host "✅ MD5 OK: $actual" -ForegroundColor Green
    }
    else {
        Write-Host "❌ MD5 KHÔNG KHỚP!" -ForegroundColor Red
        Write-Host "   Mong đợi: $expect" -ForegroundColor Red
        Write-Host "   Thực tế : $actual" -ForegroundColor Red
        throw 'File có thể bị hỏng — hãy tải lại.'
    }

    Write-Host "`nHoàn tất. File tại: $outPath" -ForegroundColor Cyan
}

# ---- Main ----
$displayPlatform = if ($Platform -in 'macOS', 'Fusion') { 'macOS' } else { $Platform }
$catalog = Get-WorkstationCatalog
if (-not $catalog) { Write-Error "Không tìm thấy phiên bản nào cho $displayPlatform."; exit 1 }

if ($List) {
    Write-Host "`nCác phiên bản $displayPlatform có sẵn:" -ForegroundColor Cyan
    $catalog | Format-Table Version, SizeMB, FileName -AutoSize
    exit 0
}

if ($Version) {
    $entry = $catalog | Where-Object { $_.Version -ieq $Version } | Select-Object -First 1
    if (-not $entry) {
        Write-Error "Không tìm thấy phiên bản '$Version' cho $displayPlatform. Dùng -List để xem danh sách."
        exit 1
    }
}
else {
    Write-Host "`nCác phiên bản $displayPlatform có sẵn:" -ForegroundColor Cyan
    for ($i = 0; $i -lt $catalog.Count; $i++) {
        '{0,3}. {1,-10} {2,8} MB  {3}' -f ($i + 1), $catalog[$i].Version, $catalog[$i].SizeMB, $catalog[$i].FileName
    }
    do {
        $choice = Read-Host "`nChọn số (1-$($catalog.Count), mặc định 1)"
        if ([string]::IsNullOrWhiteSpace($choice)) { $choice = '1' }
    } until ($choice -match '^\d+$' -and [int]$choice -ge 1 -and [int]$choice -le $catalog.Count)
    $entry = $catalog[[int]$choice - 1]
}

Invoke-Download -Entry $entry
