# Run in a separate pwsh process on Linux. Only disposable files and stub
# commands are used, including for the Windows SDK and installer operations.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$scripts = Split-Path $PSScriptRoot
$env:RUNNER_TEMP = [IO.Directory]::CreateTempSubdirectory('pigtail signing ').FullName
$env:CERTUM_THUMBPRINT = 'A' * 40
$env:CERTUM_EMAIL = $null
$env:CERTUM_TOTP_SECRET = $null
$env:PIGTAIL_VERSION = '1.2.3'

function Expect-Failure([scriptblock]$Action, [string]$Message) {
    try { & $Action } catch {
        if ($_.Exception.Message -like "*$Message*") { return }
        throw
    }
    throw "Expected failure containing $Message"
}

function java {
    if ($env:JSIGN_STOREPASS -or $env:CERTUM_EMAIL -or $env:CERTUM_TOTP_SECRET -or
        $args -notcontains "-Djsign.cachedir=$cache" -or $args -notcontains 'CERTUMCLOUD' -or
        $args -notcontains 'pigtail-session|!' -or
        $args -notcontains 'RFC3161' -or $args -notcontains $env:CERTUM_THUMBPRINT -or
        $args -match 'fixture-seed' -or $args[-1] -ne "Rusty's setup.exe") { throw 'Unexpected Jsign arguments' }
    $global:LASTEXITCODE = 1
}

function Start-Process {
    param($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru)
    if ($FilePath -eq 'msiexec.exe' -and $ArgumentList -match 'TARGETDIR="([^"]+)"') {
        $path = $Matches[1]
    } elseif ($FilePath -like '*-setup.exe' -and ($ArgumentList -join ' ') -match '/DIR="([^"]+)"') {
        $path = $Matches[1]
        $script:setupDir = $path
        if ($uninstaller) {
            New-Item -ItemType File -Force "$path/$uninstaller" | Out-Null
        }
        if ($changeBundle) { Set-Content -LiteralPath "bundles/$name.exe" 'changed after verification' }
        if ($nestedApp) { $path = Join-Path $path 'bin' }
    } else { throw "Unexpected process $FilePath" }
    Set-Content -LiteralPath (New-Item -ItemType File -Force "$path/pigtail.exe").FullName 'signed app'
    return @{ ExitCode = 0 }
}
function Get-AuthenticodeSignature($LiteralPath) {
    if (!(Test-Path -LiteralPath $LiteralPath)) { throw "Missing $LiteralPath" }
    $verified.Add($LiteralPath)
    return @{
        Status = 'Valid'
        TimeStamperCertificate = $timestamp
        SignerCertificate = @{ Thumbprint = $signer }
    }
}
function Get-ItemPropertyValue($LiteralPath, $Name) {
    if ($LiteralPath -ne 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{374D0E66-90B2-4055-A852-0AF51237DA44}_is1' -or
        $Name -ne 'InstallLocation') { throw 'Unexpected Setup registration lookup' }
    switch ($registration) {
        'missing' { return $null }
        'wrong' { return (Join-Path $script:setupDir 'other') }
        'valid' { return $script:setupDir.ToUpperInvariant() + [IO.Path]::DirectorySeparatorChar }
    }
}

Push-Location $env:RUNNER_TEMP
try {
    $cache = Join-Path $env:RUNNER_TEMP 'pigtail-jsign'
    $env:CERTUM_TOTP_SECRET = 'fixture-seed'
    Expect-Failure { & "$scripts/sign-windows.ps1" "Rusty's setup.exe" } 'Unexpected signing credentials'
    $env:CERTUM_TOTP_SECRET = $null
    Expect-Failure { & "$scripts/sign-windows.ps1" "Rusty's setup.exe" } 'Missing signing session'
    New-Item -ItemType Directory $cache | Out-Null
    Expect-Failure { & "$scripts/sign-windows.ps1" "Rusty's setup.exe" } 'Jsign failed'
    if ($env:JSIGN_STOREPASS) { throw 'Credentials leaked after failure' }

    ${env:ProgramFiles(x86)} = $env:RUNNER_TEMP
    $tool = New-Item -ItemType File -Force 'Windows Kits/10/bin/10.0.22000.0/x64/signtool.exe'
    Set-Content $tool.FullName '#!/bin/sh', 'exit "$VERIFY_STATUS"'
    chmod +x $tool.FullName
    $name = 'pigtail-v1.2.3-x86_64-pc-windows-msvc'
    $linux = 'pigtail-v1.2.3-x86_64-unknown-linux-gnu'
    New-Item -ItemType Directory 'bundles', 'linux-assets', $name | Out-Null
    Set-Content -LiteralPath @(
        "linux-assets/$linux", "linux-assets/$linux.tar.gz", 'linux-assets/pigtail_1.2.3-1_amd64.deb',
        'linux-assets/pigtail-v1.2.3-x86_64.AppImage', 'linux-assets/pigtail-screenshot.png',
        'bundles/pigtail-v1.2.3-x86_64-setup.exe', "bundles/$name.exe",
        "$name/README.md", "$name/LICENSE", "$name/pigtail.exe"
    ) 'signed app'
    Compress-Archive -LiteralPath $name -DestinationPath "bundles/$name.zip"
    $verify = { & "$scripts/verify-windows-signatures.ps1" }
    Expect-Failure $verify 'Unexpected asset count'
    Set-Content -LiteralPath "bundles/$name.msi", 'linux-assets/extra.exe' 'extra'
    Expect-Failure $verify 'Unexpected asset count'
    Remove-Item -LiteralPath 'linux-assets/extra.exe'
    $env:VERIFY_STATUS = '2'
    Expect-Failure $verify 'Authenticode verification failed'
    $env:VERIFY_STATUS = '0'
    $verified = [Collections.Generic.List[string]]::new()
    $timestamp = $true
    $signer = 'B' * 40
    Expect-Failure $verify 'configured certificate'
    $signer = $env:CERTUM_THUMBPRINT
    $timestamp = $false
    Expect-Failure $verify 'timestamped signature'
    $timestamp = $true
    Set-Content -LiteralPath "bundles/$name.exe" 'different signed app'
    Expect-Failure $verify 'differs from standalone'
    Set-Content -LiteralPath "bundles/$name.exe" 'signed app'
    $changeBundle = $false
    $nestedApp = $false
    $registration = 'valid'
    $uninstaller = $null
    Expect-Failure $verify 'Expected exactly one unins'
    foreach ($uninstaller in 'unins001.exe', 'other/unins000.exe') {
        Expect-Failure $verify 'Expected unins000.exe'
    }
    $uninstaller = 'unins000.exe'
    $nestedApp = $true
    Expect-Failure $verify 'Expected pigtail.exe'
    $nestedApp = $false
    foreach ($registration in 'missing', 'wrong') {
        Expect-Failure $verify 'Setup registration'
    }
    $registration = 'valid'
    $changeBundle = $true
    Expect-Failure $verify 'Asset changed'
    $changeBundle = $false
    Set-Content -LiteralPath "bundles/$name.exe" 'signed app'
    if (Test-Path release-assets) { throw 'Staged a failed build' }
    $verified.Clear()
    & $verify
    if ($verified.Count -ne 7 -or $verified[-1] -notlike '*/unins000.exe' -or
        @(Get-ChildItem release-assets).Count -ne 9) { throw 'Incomplete verification or staging' }
} finally {
    Pop-Location
    Remove-Item -Recurse -Force -LiteralPath $env:RUNNER_TEMP
}
