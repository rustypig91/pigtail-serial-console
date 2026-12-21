# Package one prebuilt x64 application. Only the release job supplies the Certum signer.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [Parameter(Mandatory)][string]$Executable,
    [Parameter(Mandatory)][string]$ToolDir,
    [Parameter(Mandatory)][string]$OutputDir,
    [string]$SignScript
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Checked([string]$Command, [string[]]$Arguments) {
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command failed with exit code $LASTEXITCODE" }
}

$root = Split-Path $PSScriptRoot -Parent
$wix = Join-Path $ToolDir 'wix-3.14.1'
$inno = Join-Path $ToolDir 'inno-6.7.3'
$name = "pigtail-v$Version-x86_64-pc-windows-msvc"
$setup = "pigtail-v$Version-x86_64-setup.exe"
# Isolate WiX intermediates, Inno's signed uninstaller cache and any previous builds.
$work = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$stage = Join-Path $work $name
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    $app = Join-Path $stage 'pigtail.exe'
    Copy-Item -LiteralPath $Executable -Destination $app
    Copy-Item -LiteralPath "$root/README.md", "$root/LICENSE" -Destination $stage
    $iscc = @("/DAppVersion=$Version", "/DSourceBinDir=$stage", "/O$work")
    if ($SignScript) {
        $signer = (Resolve-Path -LiteralPath $SignScript).Path
        & $signer $app
        # ISCC substitutes $q for quotes and $f for each quoted file name.
        $iscc += '/DPigtailSign'
        $iscc += '/Spigtail=pwsh.exe -NoProfile -NonInteractive -File $q' + $signer + '$q $f'
    }
    Compress-Archive -LiteralPath $stage -DestinationPath "$work/$name.zip"
    $obj = Join-Path $work 'main.wixobj'
    Invoke-Checked "$wix/candle.exe" @(
        '-nologo', '-arch', 'x64', "-dVersion=$Version", '-dPlatform=x64',
        "-dCargoTargetBinDir=$stage", '-out', $obj, "$root/crates/pigtail/wix/main.wxs"
    )
    Invoke-Checked "$wix/light.exe" @(
        '-nologo', '-ext', 'WixUIExtension', '-cultures:en-us',
        '-out', "$work/$name.msi", $obj
    )
    if ($SignScript) { & $signer "$work/$name.msi" }
    Invoke-Checked "$inno/ISCC.exe" ($iscc + "$root/crates/pigtail/packaging/windows/pigtail.iss")

    New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
    Copy-Item -LiteralPath $app -Destination "$OutputDir/$name.exe" -Force
    Copy-Item -LiteralPath "$work/$name.zip", "$work/$name.msi", "$work/$setup" -Destination $OutputDir -Force
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force
}
