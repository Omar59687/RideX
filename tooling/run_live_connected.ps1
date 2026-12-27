param(
    [string]$DeviceId,
    [string]$EnvFile = '.env.json',
    [string]$Flutter = 'flutter'
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')

if (-not (Test-Path -LiteralPath $EnvFile)) {
    throw "Environment file '$EnvFile' was not found in $((Get-Location).Path)."
}

$envData = Get-Content -LiteralPath $EnvFile -Raw | ConvertFrom-Json
$supabaseUrl = [string]$envData.SUPABASE_URL
if ([string]::IsNullOrWhiteSpace($supabaseUrl)) {
    throw "SUPABASE_URL is missing or empty in '$EnvFile'."
}

$parsedUri = $null
if (-not [System.Uri]::TryCreate($supabaseUrl, [System.UriKind]::Absolute, [ref]$parsedUri) -or
    $parsedUri.Scheme -ne 'https') {
    throw "SUPABASE_URL in '$EnvFile' must be a valid https URL."
}

$flutterArgs = @('run')
if (-not [string]::IsNullOrWhiteSpace($DeviceId)) {
    $flutterArgs += @('-d', $DeviceId)
}
$flutterArgs += @(
    "--dart-define-from-file=$EnvFile",
    '--dart-define=RIDEX_ENABLE_CASH_MATCHING_INTEGRATION=true',
    '--dart-define=RIDEX_ENABLE_TEST_DRIVER_CASH=true',
    "--dart-define=RIDEX_DRIVER_HOME_APPROVED_ENDPOINT=$supabaseUrl"
)

& $Flutter @flutterArgs
exit $LASTEXITCODE
