<#
.SYNOPSIS
  Creates the Telecom supervisor accounts from a people file (CSV) that is kept outside the
  project, because it holds names and codes. Pass its path with -CsvPath.
  Columns: code,name_ar,first_name_en,kind,department,extra_departments,machines
  Run it yourself on the CMMS server (the machine running the supabase-db container).

.DESCRIPTION
  Approved scheme (2026-12-17):
    * sign-in name  = employee code         (stored as <code>@energya.local; the web and
                                              mobile login turn "830" into that address)
    * first password = FirstName + code       (e.g. Ahmed830) - TEMPORARY: every account is
                                              flagged must_change_password, so the app forces
                                              a new password at the first sign-in.
    * role           = PRODUCTION_SUPERVISOR  (same structure as Power)
    * general supervisors: department + extra_departments (their departments show first,
      the other Telecom departments stay optional through "show other departments").
    * every supervisor is linked to their machines in public.user_machine_assignments.
  Re-runnable: an existing account (same address) is not recreated; its profile, factory
  grant and machine links are re-applied.

.PARAMETER AdminEmail
  An active ADMIN account recorded as the actor in admin_audit_log.

.PARAMETER DryRun
  Prints what would be created; changes nothing.

.EXAMPLE
  .\provision-telecom-users.ps1 -AdminEmail you@example.com -CsvPath C:\people.csv -DryRun
  .\provision-telecom-users.ps1 -AdminEmail you@example.com -CsvPath C:\people.csv
#>
param(
  [Parameter(Mandatory = $true)][string]$AdminEmail,
  [switch]$DryRun,
  [Parameter(Mandatory = $true)][string]$CsvPath,
  [string]$EnvPath = (Join-Path $PSScriptRoot '..\.env'),
  [string]$DbContainer = 'supabase-db',
  [string]$LoginDomain = 'energya.local'
)
$ErrorActionPreference = 'Stop'

function Get-EnvValue([string]$name) {
  $line = Get-Content -Encoding UTF8 $EnvPath | Where-Object { $_ -match "^$name=" } | Select-Object -First 1
  if (-not $line) { throw "$name not found in $EnvPath" }
  return ($line -split '=', 2)[1].Trim().Trim('"')
}

function Invoke-Sql([string]$sql) {
  $out = $sql | docker exec -i $DbContainer psql -v ON_ERROR_STOP=1 -X -q -t -A -U postgres -d postgres
  if ($LASTEXITCODE -ne 0) { throw "SQL failed: $sql" }
  return ($out | Where-Object { $_ -ne '' })
}

function Quote([string]$s) { if ($null -eq $s -or $s -eq '') { return 'NULL' } ; return "'" + $s.Replace("'", "''") + "'" }

$apiUrl = (Get-EnvValue 'SUPABASE_PUBLIC_URL').TrimEnd('/')
$serviceKey = Get-EnvValue 'SERVICE_ROLE_KEY'
$headers = @{ apikey = $serviceKey; Authorization = "Bearer $serviceKey" }

$adminId = Invoke-Sql "SELECT id FROM public.user_profiles WHERE lower(email) = lower($(Quote $AdminEmail)) AND upper(role) = 'ADMIN' AND is_active;"
if (-not $adminId) { throw "No active ADMIN with email $AdminEmail" }

$rows = Import-Csv -Encoding UTF8 $CsvPath
if ($rows.Count -ne 23) { throw "Expected 23 rows in $CsvPath, found $($rows.Count)" }

$created = 0; $updated = 0
foreach ($r in $rows) {
  $code = $r.code.Trim()
  $email = "$code@$LoginDomain"
  $password = "$($r.first_name_en.Trim())$code"
  if ($password.Length -lt 8) { throw "Password for $code is shorter than 8 characters; adjust first_name_en" }
  $extras = @($r.extra_departments -split ';' | Where-Object { $_ })
  $machines = @($r.machines -split ';' | Where-Object { $_ })
  $extrasSql = if ($extras.Count) { "ARRAY[" + (($extras | ForEach-Object { Quote $_ }) -join ',') + "]::text[]" } else { "'{}'::text[]" }

  $existingId = Invoke-Sql "SELECT id FROM auth.users WHERE lower(email) = lower($(Quote $email));"
  if ($DryRun) {
    Write-Host ("[dry-run] {0,-5} {1,-8} {2} -> {3} +[{4}] machines: {5} {6}" -f $code, $r.kind, $r.name_ar, $r.department, ($extras -join ','), ($machines -join ','), $(if ($existingId) { '(exists)' } else { '(new)' }))
    continue
  }

  if (-not $existingId) {
    $body = @{ email = $email; password = $password; email_confirm = $true; user_metadata = @{ full_name = $r.name_ar } } | ConvertTo-Json -Compress
    $resp = Invoke-RestMethod -Method Post -Uri "$apiUrl/auth/v1/admin/users" -Headers $headers -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body))
    $userId = $resp.id
    $created++
  } else {
    $userId = $existingId
    $updated++
  }

  $machineValues = ($machines | ForEach-Object { "($(Quote $userId), $(Quote $_), $(Quote $r.kind))" }) -join ', '
  $sql = @"
BEGIN;
SELECT private.admin_apply_profile($(Quote $adminId)::uuid, $(Quote $userId)::uuid, $(Quote $email), $(Quote $r.name_ar),
  'PRODUCTION_SUPERVISOR', $(Quote $r.department), NULL, $(Quote $code), true,
  $(if ($existingId) { "'user.update'" } else { "'user.create'" }), $extrasSql);
$(if (-not $existingId) { "UPDATE public.user_profiles SET must_change_password = true WHERE id = $(Quote $userId)::uuid;" })
INSERT INTO public.user_factory_access (user_id, factory_code, granted_by) VALUES ($(Quote $userId)::uuid, 'telecom', $(Quote $adminId)::uuid) ON CONFLICT DO NOTHING;
DELETE FROM public.user_machine_assignments WHERE user_id = $(Quote $userId)::uuid;
INSERT INTO public.user_machine_assignments (user_id, machine_id, kind) VALUES $machineValues;
COMMIT;
"@
  Invoke-Sql $sql | Out-Null
  Write-Host ("OK {0,-5} {1}  ({2})" -f $code, $r.name_ar, $(if ($existingId) { 'updated' } else { 'created' }))
}

if (-not $DryRun) {
  Write-Host ""
  Write-Host "Created: $created  Updated: $updated"
  Invoke-Sql @"
SELECT 'telecom supervisors: ' || count(*) FROM public.user_profiles up
JOIN public.factory_departments d ON d.code = up.department WHERE d.factory_code = 'telecom';
SELECT 'machine links: ' || count(*) FROM public.user_machine_assignments WHERE machine_id LIKE 'T-%';
"@ | ForEach-Object { Write-Host $_ }
  Write-Host "Sign-in: employee code + FirstName+code (e.g. 830 / Ahmed830). The app asks for a new password on first sign-in."
}
