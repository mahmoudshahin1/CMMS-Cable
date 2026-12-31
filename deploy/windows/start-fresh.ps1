# Starts the factory server clean before the launch. DELETES DATA.
#
#   .\start-fresh.ps1 -Keep "admin@example.com"              (several: separate with commas)
#   .\start-fresh.ps1 -Keep "admin@example.com" -CheckOnly   only counts: changes nothing
#
# Removes: every account except the admins named, and all reports with their photos, voice notes,
#          comments and stop times, requests, attendance and sent messages.
# Keeps:   machines, departments, the store, preventive plans, settings and the admin log.
# It takes a full backup, checks that it reads, and then waits for you to type the confirmation.
# Order on launch day: update to 1.6.0, then this, then make the accounts from the people file.
param(
  [Parameter(Mandatory = $true)][string]$Keep,
  [switch]$CheckOnly,
  [string]$Db = 'supabase-db'
)
$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false

function Stop-Here([string]$text) { Write-Host ''; Write-Host "STOPPED: $text" -ForegroundColor Red; exit 1 }

$info = docker inspect $Db | ConvertFrom-Json
if (-not $info) { Stop-Here "The database container '$Db' was not found on this computer. Is this the CMMS server?" }
$Deploy = $info[0].Config.Labels.'com.docker.compose.project.working_dir'
if (-not $Deploy -or -not (Test-Path (Join-Path $Deploy '.env'))) { Stop-Here "The project folder was not found ($Deploy)." }
$envText = [IO.File]::ReadAllText((Join-Path $Deploy '.env')).Replace("`r", '')
function EnvGet([string]$key) { $m = [regex]::Matches($envText, "(?m)^$key=(.*)$"); if ($m.Count) { $m[$m.Count - 1].Groups[1].Value.Trim().Trim('"') } else { '' } }
$PgPassword = EnvGet 'POSTGRES_PASSWORD'; $PgDb = EnvGet 'POSTGRES_DB'; if (-not $PgDb) { $PgDb = 'postgres' }
if ($Keep -notmatch '^[A-Za-z0-9._@, -]+$') { Stop-Here 'Write the admins to keep as their sign-in e-mails or codes, separated with commas.' }

function Sql([string]$query) {
  $out = docker exec -e "PGPASSWORD=$PgPassword" $Db psql -U postgres -d $PgDb -v ON_ERROR_STOP=1 -X -q -t -A -c $query
  if ($LASTEXITCODE -ne 0) { Stop-Here 'The database did not answer.' }
  return ($out -join "`n").Trim()
}

Write-Host ''
Write-Host "Server: $(EnvGet 'SUPABASE_PUBLIC_URL')   database: $PgDb   folder: $Deploy"
Write-Host ''
Write-Host 'Admin accounts on this server:'
Write-Host (Sql "SELECT '    ' || u.email || '   ' || p.full_name FROM public.user_profiles p JOIN auth.users u ON u.id = p.id WHERE p.is_active AND upper(p.role) = 'ADMIN' ORDER BY 1")
Write-Host ''
Write-Host "Kept: $Keep" -ForegroundColor Green
Write-Host (Sql "SELECT 'WILL BE DELETED: ' || (SELECT count(*) FROM auth.users) || ' accounts (less the admins kept), ' || (SELECT count(*) FROM public.work_orders) || ' reports, ' || (SELECT count(*) FROM public.work_order_attachments) || ' photos and voice notes, ' || (SELECT count(*) FROM public.work_order_comments) || ' comments, ' || (SELECT count(*) FROM public.requests) || ' requests'") -ForegroundColor Yellow
Write-Host (Sql "SELECT 'STAYS: ' || (SELECT count(*) FROM public.machines) || ' machines, ' || (SELECT count(*) FROM public.factory_departments) || ' departments, ' || (SELECT count(*) FROM public.spare_parts) || ' store items, ' || (SELECT count(*) FROM public.pm_schedule) || ' preventive plans, ' || (SELECT count(*) FROM public.admin_audit_log) || ' admin log lines'")
if ($CheckOnly) { Write-Host ''; Write-Host 'Only counted. Nothing was changed.' -ForegroundColor Green; exit 0 }
if ([Console]::IsInputRedirected) { Stop-Here 'Run this yourself in a window: the confirmation has to be typed.' }

Write-Host ''
Write-Host 'Taking a full backup...'
$backup = Join-Path $Deploy ('backups\before-start-fresh-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Force $backup | Out-Null
docker exec -e "PGPASSWORD=$PgPassword" $Db pg_dump -U postgres -d $PgDb -Fc -Z 6 --no-comments -f /tmp/cmms-fresh.dump
if ($LASTEXITCODE -ne 0) { Stop-Here 'The backup failed. Nothing was changed.' }
$toc = docker exec $Db pg_restore --list /tmp/cmms-fresh.dump
foreach ($table in 'public work_orders ', 'public user_profiles ', 'auth users ') {
  if (-not ($toc | Select-String -SimpleMatch "TABLE DATA $table")) { Stop-Here 'The backup is not readable. Nothing was changed.' }
}
docker cp "${Db}:/tmp/cmms-fresh.dump" (Join-Path $backup 'db.dump') | Out-Null
docker exec $Db rm -f /tmp/cmms-fresh.dump
if (-not (Get-Item (Join-Path $backup 'db.dump') -ErrorAction SilentlyContinue).Length) { Stop-Here 'The backup file was not written. Nothing was changed.' }
# The key that opens the saved mail and WhatsApp passwords.
docker cp "${Db}:/etc/postgresql-custom/pgsodium_root.key" (Join-Path $backup 'vault.key') 2>$null | Out-Null
Write-Host "Backup: $backup" -ForegroundColor Green

Write-Host ''
$typed = Read-Host 'This cannot be undone without the backup. Type START FRESH to delete'
if ($typed -cne 'START FRESH') { Stop-Here 'Not confirmed. Nothing was changed.' }

docker cp (Join-Path $PSScriptRoot 'start-fresh.sql') "${Db}:/tmp/start-fresh.sql" | Out-Null
docker exec -e "PGPASSWORD=$PgPassword" $Db psql -U postgres -d $PgDb -v ON_ERROR_STOP=1 -v "keep=$Keep" -X -q -f /tmp/start-fresh.sql
if ($LASTEXITCODE -ne 0) { Stop-Here 'Nothing was deleted (it is all or nothing). Send a picture of this window.' }
docker exec $Db rm -f /tmp/start-fresh.sql

Write-Host (Sql "SELECT 'NOW: ' || (SELECT count(*) FROM auth.users) || ' accounts, ' || (SELECT count(*) FROM public.work_orders) || ' reports, ' || (SELECT count(*) FROM public.machines) || ' machines'") -ForegroundColor Green
Write-Host 'Done. Sign in again, then make the accounts from the people file (Admin page, Users).'
