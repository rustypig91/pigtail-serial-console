# Exercise the pinned Jsign implementation with a synthetic cache entry.
# Neither invocation can log in to Certum because "!" is invalid Base32.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$scripts = Split-Path $PSScriptRoot
& "$scripts/install-jsign.ps1"
$jar = Join-Path $env:RUNNER_TEMP jsign.jar
$cache = [IO.Directory]::CreateTempSubdirectory('pigtail session ').FullName
$env:CERTUM_EMAIL = 'fixture@example.invalid'
$env:CERTUM_TOTP_SECRET = '!'
try {
    & java "-Djsign.cachedir=$cache" --class-path $jar "$scripts/CertumLogin.java" *> $null
    if (!$LASTEXITCODE) { throw 'A missing account token and invalid seed must fail' }
    $dir = New-Item -ItemType Directory -Path (Join-Path $cache certumcloud)
    $key = [Text.Encoding]::UTF8.GetBytes("https://cloudsign.webnotarius.pl|$env:CERTUM_EMAIL")
    $name = [Convert]::ToHexString([Security.Cryptography.SHA1]::HashData($key)).ToLowerInvariant()
    $file = Join-Path $dir.FullName "$name.json"
    $fixture = '{"access_token":"fake-token","expiration":4000000000000}'
    Set-Content -LiteralPath $file -Value $fixture -NoNewline
    $output = & java "-Djsign.cachedir=$cache" --class-path $jar "$scripts/CertumLogin.java" 2>&1
    if ($LASTEXITCODE -or $output -or (Test-Path -LiteralPath $file)) {
        throw 'Expected a silent transfer of the cached session'
    }
    $session = @(Get-ChildItem -LiteralPath $dir.FullName)
    if ($session.Count -ne 1 -or (Get-Content -Raw -LiteralPath $session[0].FullName) -ne $fixture) {
        throw 'Expected only the temporary session token'
    }
} finally {
    Remove-Item -LiteralPath $cache -Force -Recurse
    Remove-Item Env:CERTUM_EMAIL, Env:CERTUM_TOTP_SECRET
}
