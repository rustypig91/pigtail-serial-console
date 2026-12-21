# Exercise the real Inno callback (including its temporary filenames) and WiX
# with an untrusted, throwaway key. The resulting packages are never uploaded.
param([switch]$TestInstall)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$scripts = Split-Path $PSScriptRoot
$work = [IO.Directory]::CreateTempSubdirectory("Pigtail's signing test ").FullName
try {
    & "$scripts/install-jsign.ps1"
    & keytool -genkeypair -alias fixture -keyalg RSA -keysize 2048 -validity 1 `
        -dname 'CN=Pigtail CI fixture' -ext EKU=codeSigning -storetype PKCS12 `
        -keystore "$work/fixture.p12" -storepass disposable
    if ($LASTEXITCODE) { throw 'Could not create disposable certificate' }
    $signer = Join-Path $work 'test signer.ps1'
    Set-Content -LiteralPath $signer -Value @'
param([string]$Path)
& java -jar "$env:RUNNER_TEMP/jsign.jar" --keystore "$PSScriptRoot/fixture.p12" --storepass disposable --alias fixture --alg SHA-256 $Path
if ($LASTEXITCODE) { throw "Fixture signing failed for $Path" }
'@
    $tools = Join-Path $env:RUNNER_TEMP 'release-tools'
    $source = 'target/x86_64-pc-windows-msvc/release/pigtail.exe'
    $before = (Get-FileHash -LiteralPath $source).Hash
    & "$scripts/package-windows.ps1" -Version $env:VERSION -Executable $source `
        -ToolDir $tools -OutputDir "$work/packages" -SignScript $signer
    if ((Get-FileHash -LiteralPath $source).Hash -ne $before) { throw 'Modified original app' }
    $packages = @(Get-ChildItem "$work/packages" -File)
    if ($packages.Count -ne 4) { throw 'Incomplete Windows package set' }
    if ($TestInstall) {
        # Only on a disposable runner. Check the uninstaller that Setup actually installs.
        $setup = Join-Path $work "packages/pigtail-v$env:VERSION-x86_64-setup.exe"
        $installed = Join-Path $work 'installed'
        & "$scripts/install-setup-for-verification.ps1" -Setup $setup -Installed $installed
        $packages += Get-Item -LiteralPath "$installed/pigtail.exe", "$installed/unins000.exe"
    }
    foreach ($file in $packages) {
        if ($file.Extension -eq '.zip') { continue }
        $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName
        if ($signature.SignerCertificate.Subject -ne 'CN=Pigtail CI fixture') {
            throw "Missing disposable signature on $file"
        }
    }
} finally {
    Remove-Item -Recurse -Force -LiteralPath $work
}
