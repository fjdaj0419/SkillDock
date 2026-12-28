$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

$ExpectedHash = "9561244f85187e19a497e475741fa6dba0d33fb04e43c3f517718551c40c9efb"
$DepsDir = Join-Path (Get-Location) ".deps"
$TargetDir = Join-Path $DepsDir "Yams-6.1.0"
$ArchivePath = Join-Path $DepsDir "Yams.tar.gz"

if (-not (Test-Path $TargetDir)) {
    New-Item -ItemType Directory -Force -Path $DepsDir | Out-Null
    Write-Host "Downloading Yams 6.1.0..."
    Invoke-WebRequest -Uri "https://codeload.github.com/jpsim/Yams/tar.gz/refs/tags/6.1.0" -OutFile $ArchivePath -UseBasicParsing
    $ActualHash = (Get-FileHash -Path $ArchivePath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($ActualHash -ne $ExpectedHash) {
        Remove-Item -Force $ArchivePath -ErrorAction SilentlyContinue
        throw "SHA-256 checksum mismatch for Yams 6.1.0. Expected $ExpectedHash, got $ActualHash"
    }
    tar -xzf $ArchivePath -C $DepsDir
    Write-Host "Yams 6.1.0 verified and extracted."
}
