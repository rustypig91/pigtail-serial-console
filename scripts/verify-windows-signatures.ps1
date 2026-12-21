# Run on an ephemeral Windows runner with no access to the signing environment.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Assert-Signed([string]$Path) {
    & $signTool verify /pa /all /tw $Path
    # SignTool returns 2 for warnings, including a missing timestamp.
    if ($LASTEXITCODE -ne 0) { throw "Authenticode verification failed for $Path" }
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -ne 'Valid' -or !$signature.TimeStamperCertificate -or
        $signature.SignerCertificate.Thumbprint -ne $env:CERTUM_THUMBPRINT) {
        throw "Expected a timestamped signature from the configured certificate on $Path"
    }
    Write-Host "Verified $Path"
}

function Find-One([string]$Directory, [string]$Filter, [string]$RootFile) {
    $files = @(Get-ChildItem -LiteralPath $Directory -Recurse -Force -File -Filter $Filter)
    if ($files.Count -ne 1) { throw "Expected exactly one $Filter in $Directory" }
    if ($RootFile -and $files[0].FullName -ne (Join-Path $Directory $RootFile)) {
        throw "Expected $RootFile directly in $Directory"
    }
    return $files[0].FullName
}

function Assert-Assets([string]$Directory, [string[]]$Names) {
    $items = @(Get-ChildItem -LiteralPath $Directory -Force)
    if ($items.Count -ne $Names.Count) { throw "Unexpected asset count in $Directory" }
    foreach ($item in $items) {
        if ($item.PSIsContainer -or $item.Name -cnotin $Names -or !$item.Length) {
            throw "Unexpected or empty asset: $item"
        }
    }
}

function Assert-App([string]$App) {
    Assert-Signed $App
    if ((Get-FileHash -LiteralPath $App -Algorithm SHA256).Hash -ne $appHash) {
        throw "Packaged application differs from standalone executable: $App"
    }
}

$sdk = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
$signTool = Get-ChildItem "$sdk\10.*\x64\signtool.exe" |
    Sort-Object { [version]$_.Directory.Parent.Name } -Descending |
    Select-Object -First 1 -ExpandProperty FullName
if (!$signTool) { throw 'Windows SDK SignTool is required' }
if ($env:CERTUM_THUMBPRINT -notmatch '^[0-9a-f]{40}$' -or $env:PIGTAIL_VERSION -notmatch '^\d+\.\d+\.\d+$') {
    throw 'Missing or invalid release version or signer thumbprint'
}

$version = $env:PIGTAIL_VERSION
$name = "pigtail-v$version-x86_64-pc-windows-msvc"
$setupName = "pigtail-v$version-x86_64-setup.exe"
$linux = "pigtail-v$version-x86_64-unknown-linux-gnu"
Assert-Assets linux-assets @(
    $linux, "$linux.tar.gz", "pigtail_${version}-1_amd64.deb",
    "pigtail-v$version-x86_64.AppImage", 'pigtail-screenshot.png'
)
Assert-Assets bundles @("$name.exe", "$name.zip", "$name.msi", $setupName)
# Capture the exact inputs before running either installer on this runner.
$assets = Get-ChildItem -LiteralPath 'bundles', 'linux-assets' -File -Force | Get-FileHash -Algorithm SHA256
$setup = (Resolve-Path -LiteralPath "bundles/$setupName").Path
$msi = (Resolve-Path -LiteralPath "bundles/$name.msi").Path
Assert-Signed $setup
Assert-Signed $msi
Assert-Signed "bundles/$name.exe"
$appHash = (Get-FileHash -LiteralPath "bundles/$name.exe" -Algorithm SHA256).Hash

$work = Join-Path $env:RUNNER_TEMP ([guid]::NewGuid().ToString())
$portable = Join-Path $work 'portable'
Expand-Archive -LiteralPath "bundles/$name.zip" -DestinationPath $portable
Assert-Assets "$portable/$name" @('pigtail.exe', 'README.md', 'LICENSE')
if (@(Get-ChildItem -LiteralPath $portable -Force).Count -ne 1) { throw 'Unexpected ZIP contents' }
Assert-App (Join-Path $portable "$name/pigtail.exe")

$layout = Join-Path $work 'msi'
$process = Start-Process msiexec.exe -ArgumentList "/a `"$msi`" /qn TARGETDIR=`"$layout`"" -Wait -PassThru
if ($process.ExitCode -ne 0) { throw "MSI extraction failed ($($process.ExitCode))" }
Assert-App (Find-One $layout 'pigtail.exe')

$installed = Join-Path $work 'installed'
$process = Start-Process $setup -Wait -PassThru -ArgumentList @(
    '/CURRENTUSER', '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=`"$installed`""
)
if ($process.ExitCode -ne 0) { throw "Inno installation failed ($($process.ExitCode))" }
# The updater identifies Setup installations by unins000.exe beside pigtail.exe.
Assert-App (Find-One $installed 'pigtail.exe' -RootFile 'pigtail.exe')
Assert-Signed (Find-One $installed 'unins*.exe' -RootFile 'unins000.exe')

# Keep the staging directory beside its destination so the final rename cannot
# merge the verified files into an existing release-assets directory.
$stage = New-Item -ItemType Directory -Path "staging-$([guid]::NewGuid())"
foreach ($asset in $assets) {
    $copy = Copy-Item -LiteralPath $asset.Path -Destination $stage.FullName -PassThru
    if ((Get-FileHash -LiteralPath $copy.FullName -Algorithm SHA256).Hash -ne $asset.Hash) {
        throw "Asset changed during verification: $($asset.Path)"
    }
}
Rename-Item -LiteralPath $stage.FullName -NewName 'release-assets'
