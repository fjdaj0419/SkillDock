param(
    [ValidateSet("release", "debug")]
    [string]$Mode = "release"
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

& (Join-Path $PSScriptRoot "Tools\prepare.ps1")

Write-Host "Building SkillDock ($Mode) for Windows..."
swift build -c $Mode --product skilldock
$BinPath = (swift build -c $Mode --show-bin-path).Trim()

$OutDir = Join-Path $PSScriptRoot "dist\SkillDock-windows"
if (Test-Path $OutDir) { Remove-Item -Recurse -Force $OutDir }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $OutDir "Interface") | Out-Null

Copy-Item -Force (Join-Path $BinPath "skilldock.exe") (Join-Path $OutDir "skilldock.exe")
Copy-Item -Force (Join-Path $PSScriptRoot "Interface\*") (Join-Path $OutDir "Interface\")

# Bundle required Swift Windows runtime DLLs next to skilldock.exe so end users do not need Swift installed.
$SwiftCmd = Get-Command swift.exe -ErrorAction SilentlyContinue
if ($SwiftCmd) {
    $ToolchainBin = Split-Path -Parent $SwiftCmd.Source
    $RuntimeCandidates = @(
        (Join-Path $env:LOCALAPPDATA "Programs\Swift\Runtimes"),
        (Join-Path (Split-Path -Parent (Split-Path -Parent $ToolchainBin)) "Runtimes"),
        $ToolchainBin
    )
    $CopiedDlls = @{}
    foreach ($Base in $RuntimeCandidates) {
        if ($Base -and (Test-Path $Base)) {
            Get-ChildItem -Path $Base -Filter "*.dll" -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                if (-not $CopiedDlls.ContainsKey($_.Name)) {
                    # Focus on Swift/Foundation/Dispatch/ICU/Blocks/libxml/curl runtime DLLs needed by skilldock.exe
                    if ($_.Name -match "^(swift|Foundation|dispatch|BlocksRuntime|icudt|icuin|icuuc|libcurl|libxml|zlib|concrt|msvcp|vcruntime|_InternalSwiftScan|Synchronization|Testing|XCTest)") {
                        Copy-Item -Force $_.FullName (Join-Path $OutDir $_.Name)
                        $CopiedDlls[$_.Name] = $true
                    }
                }
            }
        }
    }
}

$YamsLic = Get-Content (Join-Path $PSScriptRoot ".deps\Yams-6.1.0\LICENSE") -Raw
$YamlLic = Get-Content (Join-Path $PSScriptRoot "Tools\LibYAML-LICENSE.txt") -Raw
Set-Content -Path (Join-Path $OutDir "ThirdPartyNotices.txt") -Value ($YamsLic + "`r`n" + $YamlLic) -Encoding UTF8

$Launcher = @"
@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo Starting SkillDock Desktop UI...
"%~dp0skilldock.exe" ui
pause
"@
Set-Content -Path (Join-Path $OutDir "SkillDock-UI.bat") -Value $Launcher -Encoding ASCII

Write-Host "Done! Packaged Windows bundle at: $OutDir"
Write-Host "  - CLI:        $OutDir\skilldock.exe"
Write-Host "  - Desktop UI: Double-click $OutDir\SkillDock-UI.bat"
