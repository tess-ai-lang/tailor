# Tailor CLI executable build script (tessc 0.6.29+)
#
# Usage (Windows PowerShell 5.1 / PowerShell 7+; other platforms may use pwsh):
#   powershell -File build.ps1 [-OutputDir dist] [-Platform win|posix]
#
# Compiles src/main.tess in static plugin mode using the root tess.toml manifest.
# The selected platform maps to a tessc target triple (win ->
# x86_64-pc-windows-msvc, posix -> x86_64-unknown-linux-gnu) and is passed as
# --target so tessc merges the matching [build.<triple>] table. Plugin bridge
# builds only support the host target (cross-target fails with E4020).
# Runtime files (OpenSSL 3 DLLs and CA certificate bundle) are declared in
# the target-specific tess.toml [build.<triple>] copy lists and copied to the
# output directory by tessc during compilation; this script does not copy any
# files itself.
# Prints the command text of each step before executing it. Any failure aborts
# the build.

param(
    [string]$OutputDir = "dist",
    [ValidateSet("win", "posix")]
    [string]$Platform = $(if ($env:OS -eq "Windows_NT") { "win" } else { "posix" })
)

function Show-Step([string]$Command) {
    Write-Host "> $Command"
}

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path $PSScriptRoot).Path
if (-not [System.IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir = Join-Path $RepoRoot $OutputDir
}

Show-Step "Get-Command tessc -ErrorAction SilentlyContinue"
if ($null -eq (Get-Command tessc -ErrorAction SilentlyContinue)) {
    throw "tessc not found in PATH"
}

$Manifest = Join-Path $RepoRoot "tess.toml"
$ManifestText = Get-Content -Raw -Encoding UTF8 $Manifest
if ($ManifestText -notmatch '(?ms)^\s*\[package\].*?^\s*name\s*=\s*"([^"]+)"') {
    throw "package name not found in [package] section of $Manifest"
}
$PackageName = $Matches[1]
if ($ManifestText -notmatch '(?ms)^\s*\[package\].*?^\s*version\s*=\s*"([^"]+)"') {
    throw "package version not found in [package] section of $Manifest"
}
$Version = $Matches[1]

$Target = if ($Platform -eq "win") { "x86_64-pc-windows-msvc" } else { "x86_64-unknown-linux-gnu" }
$ExeName = if ($Platform -eq "win") { "$PackageName.exe" } else { $PackageName }
$Exe = Join-Path $OutputDir $ExeName
Show-Step "New-Item -ItemType Directory -Path `"$OutputDir`" -Force"
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
if (Test-Path $Exe) {
    Show-Step "Remove-Item -Force `"$Exe`""
    Remove-Item -Force $Exe
}

Show-Step "Push-Location `"$RepoRoot`""
Push-Location $RepoRoot
try {
    Show-Step "tessc build --target $Target --plugin-mode=static -o `"$Exe`" `"src/main.tess`""
    & tessc build --target $Target --plugin-mode=static -o $Exe "src/main.tess"
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Exe)) {
        throw "tessc build failed"
    }
} finally {
    Show-Step "Pop-Location"
    Pop-Location
}

Write-Host "Tailor CLI executable built"
Write-Host "  package  : $PackageName"
Write-Host "  version  : $Version"
Write-Host "  platform : $Platform"
Write-Host "  exe      : $Exe"
Write-Host "  size     : $((Get-Item $Exe).Length) bytes"
