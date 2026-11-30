# Read-only by default. Staging-only migration dry run with explicit human gate.
# Requires authenticated Supabase CLI v3, Git and an unchanged RideX checkout.
[CmdletBinding()]
param([switch]$Apply)

$ErrorActionPreference = 'Stop'
$Target = 'jhomdckzclgsxzubwpfq'
$OriginalProtected = 'ykasivejjchupswqyxpm'
$ReviewedBase = '496cc2dbc397a1920affec0403135ebd75a80f0f'
$ExpectedMigrationCount = 46

if ($Target -eq $OriginalProtected) { throw 'Refusing to target the original RideX Supabase project.' }
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Push-Location $RepoRoot
try {
    $top = (& git rev-parse --show-toplevel).Trim()
    if ($LASTEXITCODE -ne 0 -or [IO.Path]::GetFullPath($top) -ne [IO.Path]::GetFullPath($RepoRoot)) {
        throw 'Run from the checked-out RideX repository only.'
    }
    & git merge-base --is-ancestor $ReviewedBase HEAD
    if ($LASTEXITCODE -ne 0) { throw "Current branch must descend from reviewed base $ReviewedBase." }
    $changes = @(& git status --porcelain)
    if ($LASTEXITCODE -ne 0 -or ($changes | Where-Object { $_ })) {
        throw 'Working tree must be clean before staging migration preflight.'
    }
    $migrations = @(Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'supabase\migrations') -Filter '*.sql' -File)
    if ($migrations.Count -ne $ExpectedMigrationCount) {
        throw "Expected $ExpectedMigrationCount migrations, found $($migrations.Count)."
    }
    Write-Host "Protected original (never target): $OriginalProtected"
    Write-Host "Approved isolated staging target: $Target"
    Write-Host "Source commit: $((& git rev-parse HEAD).Trim())"
    Write-Host 'Checking Supabase CLI version and db push flags...'
    & npx --yes supabase@3.4.0 --version
    if ($LASTEXITCODE -ne 0) { throw 'Supabase CLI is unavailable.' }
    & npx --yes supabase@3.4.0 db push --help | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Supabase CLI db push command is unavailable.' }

    Write-Host 'STAGING DRY RUN: no migrations are applied.'
    & npx --yes supabase@3.4.0 db push --dry-run "--remote=$Target" --skip-vault
    if ($LASTEXITCODE -ne 0) { throw 'Staging dry run failed. No apply attempted.' }

    if (-not $Apply) {
        Write-Host 'Done: dry run only. Review reported target and all 46 migration names.'
        return
    }
    Write-Warning 'The following step would modify only the isolated staging database.'
    Write-Warning 'Do not continue unless dry run explicitly lists exactly 46 expected migrations, no seed or unexpected operation.'
    $expected = "APPLY 46 TO $Target"
    $typed = Read-Host "Type exactly [$expected] after independently reviewing dry run"
    if ($typed -cne $expected) { throw 'Confirmation does not match. No migrations applied.' }
    & npx --yes supabase@3.4.0 db push "--remote=$Target" --skip-vault
    if ($LASTEXITCODE -ne 0) { throw 'Staging db push failed. Review partial migration history before retrying.' }
    Write-Host 'Staging migration command completed; verify remote migration history and RLS tests before use.'
}
finally {
    Pop-Location
}
