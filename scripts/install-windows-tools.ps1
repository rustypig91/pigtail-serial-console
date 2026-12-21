# Use a fresh tool directory on signing runners. Local builds reuse extracted tools.
param([Parameter(Mandatory)][string]$ToolDir)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-VerifiedDownload([string]$Url, [string]$File, [string]$Hash) {
    Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $File
    if ((Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -ne $Hash) {
        throw "Unexpected SHA-256 for $Url"
    }
}

New-Item -ItemType Directory -Force -Path $ToolDir | Out-Null
$wix = Join-Path $ToolDir 'wix-3.14.1'
$inno = Join-Path $ToolDir 'inno-6.7.3'
if (!(Test-Path -LiteralPath "$wix/light.exe")) {
    $zip = Join-Path $ToolDir 'wix-3.14.1.zip'
    Get-VerifiedDownload 'https://github.com/wixtoolset/wix3/releases/download/wix3141rtm/wix314-binaries.zip' `
        $zip '6ac824e1642d6f7277d0ed7ea09411a508f6116ba6fae0aa5f2c7daa2ff43d31'
    Expand-Archive -LiteralPath $zip -DestinationPath $wix -Force
}
if (!(Test-Path -LiteralPath "$inno/ISCC.exe")) {
    $installer = Join-Path $ToolDir 'innosetup-6.7.3.exe'
    Get-VerifiedDownload 'https://github.com/jrsoftware/issrc/releases/download/is-6_7_3/innosetup-6.7.3.exe' `
        $installer '9c73c3bae7ed48d44112a0f48e66742c00090bdb5bef71d9d3c056c66e97b732'
    $process = Start-Process -FilePath $installer -Wait -PassThru -WindowStyle Hidden -ArgumentList @(
        '/PORTABLE=1', '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=`"$inno`""
    )
    if ($process.ExitCode -ne 0) { throw "Unpacking Inno Setup failed: $($process.ExitCode)" }
}
