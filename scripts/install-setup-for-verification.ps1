# Only for disposable Windows runners. Setup also writes per-user registry entries.
param(
    [Parameter(Mandatory)][string]$Setup,
    [Parameter(Mandatory)][string]$Installed
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$process = Start-Process $Setup -Wait -PassThru -ArgumentList @(
    '/CURRENTUSER', '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=`"$Installed`""
)
if ($process.ExitCode -ne 0) { throw "Inno installation failed ($($process.ExitCode))" }

# The updater resolves /CURRENTUSER from this AppId and the installation path.
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{374D0E66-90B2-4055-A852-0AF51237DA44}_is1'
$location = Get-ItemPropertyValue -LiteralPath $key -Name InstallLocation -ErrorAction SilentlyContinue
if (!$location -or [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($location)) -ne $Installed) {
    throw "Expected per-user Setup registration for $Installed"
}
