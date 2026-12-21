<#
.SYNOPSIS
Build all Windows x64 release assets, downloading portable packaging tools as needed.
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Checked {
    param([string]$Command, [string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command failed with exit code $LASTEXITCODE" }
}

if ($env:OS -ne 'Windows_NT') { throw 'Run this script on Windows.' }
foreach ($tool in @('cargo', 'rustup')) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "Install $tool first (see README.md)." }
}
$root = Split-Path $PSScriptRoot -Parent
$previousTargetDir = $env:CARGO_TARGET_DIR
Push-Location $root
try {
    $env:CARGO_TARGET_DIR = Join-Path $root 'target'
    $target = 'x86_64-pc-windows-msvc'
    $metadata = & cargo metadata --locked --no-deps --format-version 1
    if ($LASTEXITCODE -ne 0) { throw 'cargo metadata failed' }
    $version = (($metadata | ConvertFrom-Json).packages | Where-Object name -eq 'pigtail').version
    $out = Join-Path $root "target/release-assets/$target"
    $toolDir = Join-Path $root 'target/release-tools'
    & "$PSScriptRoot/install-windows-tools.ps1" -ToolDir $toolDir
    Invoke-Checked rustup @('target', 'add', $target)
    Invoke-Checked cargo @('build', '--locked', '--release', '--workspace', '--target', $target)
    $bin = Join-Path $root "target/$target/release"
    & "$PSScriptRoot/package-windows.ps1" -Version $version -Executable "$bin/pigtail.exe" `
        -ToolDir $toolDir -OutputDir $out
    Write-Host "`nRelease assets: $out"
} finally {
    $env:CARGO_TARGET_DIR = $previousTargetDir
    Pop-Location
}
