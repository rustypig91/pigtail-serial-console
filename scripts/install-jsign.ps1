$ErrorActionPreference = 'Stop'
$jar = Join-Path $env:RUNNER_TEMP jsign.jar
if (!(Test-Path -LiteralPath $jar)) {
    Invoke-WebRequest https://github.com/ebourg/jsign/releases/download/7.7/jsign-7.7.jar -OutFile $jar
}
if ((Get-FileHash $jar -Algorithm SHA256).Hash -ne '61045bff112a523422fc0a8aa90b45c3606666608ad07b180809adc25dea4db1') {
    throw 'Unexpected Jsign checksum'
}
