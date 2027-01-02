# Starts the factory server clean before the launch. DELETES DATA.
#
#   .\start-fresh.ps1 -Keep "admin@example.com" -CheckOnly   only counts: changes nothing
#   .\start-fresh.ps1 -Keep "admin@example.com"              (several: separate with commas)
#   .\start-fresh.ps1 -Undo      puts back what the run removed (anything entered since is lost)
#   .\start-fresh.ps1 -Forget    once you are sure: deletes the copy kept for -Undo
#
# Removes: every account except the admins named, and all reports with their photos, voice notes,
#          comments and stop times, requests, attendance and sent messages.
# Keeps:   machines, departments, the store, preventive plans, settings and the admin log.
# The photo and voice files themselves stay on the disk, so -Undo brings them back with the rest.
# Do not clean the storage folder or volume until the launch is accepted.
# Order on launch day: update (update.ps1), then this, then make the accounts from the people file.
# Run -Forget before any later update. If Windows refuses to run the script, start it as:
#   powershell -ExecutionPolicy Bypass -File .\start-fresh.ps1 -Keep "admin@example.com" -CheckOnly
param(
  [string]$Keep,
  [switch]$CheckOnly,
  [switch]$Undo,
  [switch]$Forget,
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

function Sql([string]$query) {
  $out = docker exec -e "PGPASSWORD=$PgPassword" $Db psql -U postgres -d $PgDb -v ON_ERROR_STOP=1 -X -q -t -A -c $query
  if ($LASTEXITCODE -ne 0) { Stop-Here 'The database did not answer.' }
  return ($out -join "`n").Trim()
}
function Run-File([string]$name, [string[]]$more) {
  docker cp (Join-Path $PSScriptRoot $name) "${Db}:/tmp/$name" | Out-Null
  if ($LASTEXITCODE -ne 0) { Stop-Here "The file $name could not be copied. Nothing was changed." }
  docker exec -e "PGPASSWORD=$PgPassword" $Db psql -U postgres -d $PgDb -v ON_ERROR_STOP=1 @more -X -q -f "/tmp/$name"
  $ok = ($LASTEXITCODE -eq 0)
  docker exec $Db rm -f "/tmp/$name"
  if (-not $ok) { Stop-Here 'Nothing was changed (it is all or nothing). Send a picture of this window.' }
}
function Confirm-Typed([string]$word) {
  if ([Console]::IsInputRedirected) { Stop-Here 'Run this yourself in a window: the confirmation has to be typed.' }
  if ((Read-Host "Type $word to go on") -cne $word) { Stop-Here 'Not confirmed. Nothing was changed.' }
}
function Take-Backup([string]$label) {
  Write-Host ''
  Write-Host 'Taking a full backup...'
  $backup = Join-Path $Deploy ("backups\$label-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
  New-Item -ItemType Directory -Force $backup | Out-Null
  docker exec -e "PGPASSWORD=$PgPassword" $Db pg_dump -U postgres -d $PgDb -Fc -Z 6 --no-comments -f /tmp/cmms-fresh.dump
  if ($LASTEXITCODE -ne 0) { Stop-Here 'The backup failed. Nothing was changed.' }
  $toc = docker exec $Db pg_restore --list /tmp/cmms-fresh.dump
  foreach ($table in 'public work_orders ', 'public user_profiles ', 'auth users ') {
    if (-not ($toc | Select-String -SimpleMatch "TABLE DATA $table")) { Stop-Here 'The backup is not readable. Nothing was changed.' }
  }
  $size = [long](docker exec $Db stat -c %s /tmp/cmms-fresh.dump)
  $drive = (Get-Item $Deploy).PSDrive
  if ($drive.Free -and $drive.Free -lt $size + 1GB) { Stop-Here 'Not enough free space on the disk for the backup. Nothing was changed.' }
  docker cp "${Db}:/tmp/cmms-fresh.dump" (Join-Path $backup 'db.dump') | Out-Null
  if ($LASTEXITCODE -ne 0) { Stop-Here 'The backup could not be copied out. Nothing was changed.' }
  if (-not $size -or (Get-Item (Join-Path $backup 'db.dump') -ErrorAction SilentlyContinue).Length -ne $size) { Stop-Here 'The backup file is not whole. Nothing was changed.' }
  docker exec $Db rm -f /tmp/cmms-fresh.dump
  # The key that opens the saved mail and WhatsApp passwords.
  docker cp "${Db}:/etc/postgresql-custom/pgsodium_root.key" (Join-Path $backup 'vault.key') 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0) { Write-Host 'Note: the vault key was not copied; after a restore from this file the mail and WhatsApp passwords are typed again.' -ForegroundColor Yellow }
  Write-Host "Backup: $backup" -ForegroundColor Green
}
$counts = "SELECT 'NOW: ' || (SELECT count(*) FROM auth.users) || ' accounts, ' || (SELECT count(*) FROM public.work_orders) || ' reports, ' || (SELECT count(*) FROM public.machines) || ' machines'"

Write-Host ''
Write-Host "Server: $(EnvGet 'SUPABASE_PUBLIC_URL')   database: $PgDb   folder: $Deploy"
Write-Host ''

if ($Undo) {
  if ((Sql "SELECT count(*) FROM pg_namespace WHERE nspname = 'start_fresh_undo'") -ne '1') { Stop-Here 'There is nothing to take back.' }
  Write-Host (Sql "SELECT 'The copy was made ' || to_char(at AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || ' and holds ' || accounts || ' accounts, ' || reports || ' reports.' FROM start_fresh_undo.about")
  Write-Host (Sql $counts)
  Write-Host 'Everything entered since the copy is LOST: reports, accounts, store lines, settings.' -ForegroundColor Yellow
  Take-Backup 'before-undo'
  Confirm-Typed 'PUT BACK'
  Run-File 'undo-start-fresh.sql' @()
  Write-Host (Sql $counts) -ForegroundColor Green
  Write-Host 'Done. Everybody signs in again.'
  exit 0
}
if ($Forget) {
  Write-Host 'After this, -Undo is no longer possible.' -ForegroundColor Yellow
  Confirm-Typed 'FORGET'
  Sql 'SET client_min_messages = warning; DROP SCHEMA IF EXISTS start_fresh_undo CASCADE' | Out-Null
  Write-Host 'The copy is deleted.' -ForegroundColor Green
  exit 0
}

if ($Keep -notmatch '^[A-Za-z0-9._@, -]+$') { Stop-Here 'Give the admins to keep with -Keep: their sign-in e-mails or codes, separated with commas.' }
$list = "string_to_array(replace(lower('$Keep'), ' ', ''), ',')"
$admins = "FROM public.user_profiles p JOIN auth.users u ON u.id = p.id WHERE p.is_active AND upper(p.role) = 'ADMIN'"
Write-Host 'Admin accounts on this server:'
Write-Host (Sql "SELECT '    ' || u.email || '   ' || p.full_name $admins ORDER BY 1")
Write-Host ''
Write-Host 'Kept:' -ForegroundColor Green
Write-Host (Sql "SELECT coalesce(string_agg('    ' || u.email, chr(10)), '    NONE of the names given is an active admin') $admins AND (lower(u.email) = ANY ($list) OR lower(coalesce(p.employee_code, '')) = ANY ($list))") -ForegroundColor Green
Write-Host (Sql "SELECT 'WILL BE DELETED: ' || (SELECT count(*) FROM auth.users) || ' accounts (less the admins kept), ' || (SELECT count(*) FROM public.work_orders) || ' reports, ' || (SELECT count(*) FROM public.work_order_attachments) || ' photos and voice notes, ' || (SELECT count(*) FROM public.work_order_comments) || ' comments, ' || (SELECT count(*) FROM public.requests) || ' requests'") -ForegroundColor Yellow
Write-Host (Sql "SELECT 'TIED TO PEOPLE, TO BE SET AGAIN AFTERWARDS: ' || (SELECT count(*) FROM public.department_engineers) || ' department engineers, ' || (SELECT count(*) FROM public.user_machine_assignments) || ' machines of supervisors, ' || (SELECT count(*) FROM public.workshop_members) || ' workshop members, ' || (SELECT count(*) FROM public.report_recipients) || ' report recipients, ' || (SELECT count(*) FROM public.pm_templates WHERE technician_id IS NOT NULL) || ' plans with a technician'") -ForegroundColor Yellow
Write-Host (Sql "SELECT 'PARTS taken for trial reports stay taken from the store: ' || (SELECT count(*) FROM public.stock_movements WHERE work_order_id IS NOT NULL) || ' lines. Correct the quantities in the store page if they were practice only.'") -ForegroundColor Yellow
Write-Host (Sql "SELECT 'STAYS: ' || (SELECT count(*) FROM public.machines) || ' machines, ' || (SELECT count(*) FROM public.factory_departments) || ' departments, ' || (SELECT count(*) FROM public.spare_parts) || ' store items, ' || (SELECT count(*) FROM public.pm_schedule) || ' preventive plans, ' || (SELECT count(*) FROM public.admin_audit_log) || ' admin log lines'")
if ($CheckOnly) { Write-Host ''; Write-Host 'Only counted. Nothing was changed.' -ForegroundColor Green; exit 0 }

Take-Backup 'before-start-fresh'

Write-Host ''
Write-Host 'This deletes the accounts and reports counted above.' -ForegroundColor Yellow
Confirm-Typed 'START FRESH'
Run-File 'start-fresh.sql' @('-v', "keep=$Keep")

Write-Host (Sql $counts) -ForegroundColor Green
Write-Host 'Done. Sign in again, then make the accounts from the people file (Admin page, Users).'
Write-Host 'If something is wrong: .\start-fresh.ps1 -Undo . When you are sure: .\start-fresh.ps1 -Forget'
