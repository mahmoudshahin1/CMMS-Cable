# Updates the CMMS on the factory server (Windows + Docker Desktop) in one go.
# Started in the package folder, as its CLAUDE.md says. Can be run again at any time: what is done is skipped.
#
#   update.ps1              does everything
#   update.ps1 -CheckOnly   only looks: changes nothing
#   update.ps1 -NoApp       everything but the phone app: the phones keep the one they have
#
# The package (site, phone app, server-key.sha256) is made ready on this server by prepare.ps1.
# Order: checks, full backup, a trial of the database updates that is taken back, database, sign-in lock, mail function, missing accounts, project files, site and app.
# It stops at the first problem and says what to send. The backup folder is printed at the end.
param(
  [switch]$CheckOnly,
  [switch]$SkipAccounts,
  [switch]$NoApp,
  # Other names are only for trying it next to a running system.
  [string]$Site = 'http://localhost:3400',
  [string]$Db = 'supabase-db',
  [string]$Auth = 'supabase-auth',
  [string]$Functions = 'supabase-edge-functions'
)
$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
$Utf8 = New-Object System.Text.UTF8Encoding $false
$Pkg = Split-Path -Parent $MyInvocation.MyCommand.Path
$Release = '1.8.0'
$script:step = 0

function Step([string]$text) { $script:step++; Write-Host ''; Write-Host ("[{0}] {1}" -f $script:step, $text) -ForegroundColor Cyan }
function Good([string]$text) { Write-Host "    OK  $text" -ForegroundColor Green }
function Note([string]$text) { Write-Host "    --  $text" -ForegroundColor Yellow }
function Stop-Here([string]$text) {
  Write-Host ''; Write-Host "STOPPED: $text" -ForegroundColor Red
  if ($script:backup) { Write-Host "Backup taken before any change: $script:backup" }
  Write-Host 'Take a picture of this window and send it. Do not repeat steps by hand.'
  exit 1
}
# Runs SQL in the database container from a file, so quotes and Arabic arrive as they are.
function Sql([string]$text, [string]$user = 'postgres', [switch]$OneTransaction) {
  $tmp = Join-Path $env:TEMP 'cmms-update.sql'
  [IO.File]::WriteAllText($tmp, $text, $Utf8)
  docker cp $tmp "${Db}:/tmp/cmms-update.sql" | Out-Null
  $a = @('exec', '-e', "PGPASSWORD=$PgPassword", '-e', 'PGOPTIONS=-c client_min_messages=warning', $Db, 'psql', '-U', $user, '-d', $PgDb, '-v', 'ON_ERROR_STOP=1', '-X', '-q', '-t', '-A')
  if ($OneTransaction) { $a += '-1' }
  $out = & docker @a -f /tmp/cmms-update.sql
  $script:sqlOk = ($LASTEXITCODE -eq 0)
  Remove-Item $tmp -ErrorAction SilentlyContinue
  return ($out -join "`n").Trim()
}
function Q($v) { if ($null -eq $v -or "$v" -eq '') { 'NULL' } else { "'" + "$v".Replace("'", "''") + "'" } }
function Http([string]$method, [string]$path, [hashtable]$headers, [string]$body) {
  try {
    $p = @{ Uri = "$Site$path"; Method = $method; Headers = $headers; UseBasicParsing = $true; TimeoutSec = 40 }
    if ($body) { $p.Body = [Text.Encoding]::UTF8.GetBytes($body); $p.ContentType = 'application/json; charset=utf-8' }
    $r = Invoke-WebRequest @p
    return @{ Code = [int]$r.StatusCode; Body = $r.Content }
  } catch {
    $code = 0; if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
    return @{ Code = $code; Body = "$($_.Exception.Message)" }
  }
}
function Wait-Healthy([string]$name, [int]$seconds) {
  for ($i = 0; $i -lt $seconds; $i += 3) {
    $s = (docker inspect $name | ConvertFrom-Json)[0].State
    if (($s.Health -and $s.Health.Status -eq 'healthy') -or (-not $s.Health -and $s.Running)) { return $true }
    Start-Sleep -Seconds 3
  }
  return $false
}

# The updates and a check that reports really follow the flow somebody confirmed, in one transaction that is taken back.
function Try-Flows([object[]]$updates) {
  $script:flowNotes = @()
  $text = "BEGIN;`nSET LOCAL lock_timeout = '20s';`n"
  foreach ($f in $updates) { $text += [IO.File]::ReadAllText($f.FullName).Replace("`r", '') + "`n" }
  $text += [IO.File]::ReadAllText((Join-Path $Pkg 'project\deploy\factory\flow-check.sql')).Replace("`r", '')
  $said = Sql $text
  $lines = @($said -split "`n" | Where-Object { $_ -like 'ok  *' })
  foreach ($n in @($said -split "`n" | Where-Object { $_ -like 'note *' })) { $script:flowNotes += @($n.Substring(5).Trim()) }
  $script:flowsOk = $script:sqlOk -and ($said -like '*FLOW CHECK OK*')
  return $lines
}

# The build number (versionCode) written inside an app file; 0 when it cannot be read.
function Get-ApkBuild([string]$path) {
  try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($path)
    try {
      $memory = New-Object IO.MemoryStream
      $stream = $zip.GetEntry('AndroidManifest.xml').Open(); $stream.CopyTo($memory); $stream.Dispose()
    } finally { $zip.Dispose() }
    $x = $memory.ToArray()
    # Android's binary XML: a list of chunks. One maps attribute names to their numbers,
    # and the first start-of-element chunk is <manifest>.
    $at = 8; $ids = @()
    while ($at + 8 -le $x.Length) {
      $type = [BitConverter]::ToUInt16($x, $at); $size = [BitConverter]::ToInt32($x, $at + 4)
      if ($size -lt 8) { return 0 }
      if ($type -eq 0x0180) { for ($i = $at + 8; $i -lt $at + $size; $i += 4) { $ids += [BitConverter]::ToInt32($x, $i) } }
      if ($type -eq 0x0102) {
        $first = $at + 16 + [BitConverter]::ToUInt16($x, $at + 24)
        $count = [BitConverter]::ToUInt16($x, $at + 28)
        for ($n = 0; $n -lt $count; $n++) {
          $a = $first + 20 * $n
          $name = [BitConverter]::ToInt32($x, $a + 4)
          if ($name -lt $ids.Count -and $ids[$name] -eq 0x0101021b) { return [BitConverter]::ToInt32($x, $a + 16) }
        }
        return 0
      }
      $at += $size
    }
    return 0
  } catch { return 0 }
}
Write-Host "CMMS update $Release" -ForegroundColor White

# ---------------------------------------------------------------- checks
Step 'Looking at this server'
docker version --format 'ok' | Out-Null
if ($LASTEXITCODE -ne 0) { Stop-Here 'Docker is not running. Open Docker Desktop, wait until it is ready, then start again.' }
$info = docker inspect $Db | ConvertFrom-Json
if (-not $info) { Stop-Here "The database container '$Db' was not found on this computer. Is this the CMMS server?" }
if ($info[0].State.Health.Status -ne 'healthy') { Stop-Here "The database is '$($info[0].State.Health.Status)'. Start the system first and wait until it is healthy." }
$Deploy = $info[0].Config.Labels.'com.docker.compose.project.working_dir'
if (-not $Deploy -or -not (Test-Path (Join-Path $Deploy '.env'))) { Stop-Here "The project folder was not found ($Deploy)." }
$Project = Split-Path -Parent $Deploy
Good "project folder: $Project"

$envText = [IO.File]::ReadAllText((Join-Path $Deploy '.env')).Replace("`r", '')
function EnvGet([string]$key) { $m = [regex]::Matches($envText, "(?m)^$key=(.*)$"); if ($m.Count) { $m[$m.Count - 1].Groups[1].Value.Trim().Trim('"') } else { '' } }
$PgPassword = EnvGet 'POSTGRES_PASSWORD'; $PgDb = EnvGet 'POSTGRES_DB'; if (-not $PgDb) { $PgDb = 'postgres' }
$Anon = EnvGet 'ANON_KEY'; $Service = EnvGet 'SERVICE_ROLE_KEY'

$sha = [Security.Cryptography.SHA256]::Create()
foreach ($need in 'server-key.sha256', 'web-dist\index.html') { if (-not (Test-Path (Join-Path $Pkg $need))) { Stop-Here "The package is not ready: $need is missing. Run prepare.ps1 first." } }
if (-not $NoApp -and -not (Test-Path (Join-Path $Pkg 'cmms-mobile.apk'))) { Stop-Here 'cmms-mobile.apk is missing. Run prepare.ps1 with the key, or use -NoApp to leave the phones on the app they have.' }
$hash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Anon)) | ForEach-Object { $_.ToString('x2') })
if ($hash -ne (Get-Content (Join-Path $Pkg 'server-key.sha256') -Raw).Trim()) { Stop-Here 'This app and site were built for a server with another key. They would not be able to sign in here.' }
Good 'the phone app and the site carry the key of this server'
if ((EnvGet 'DISABLE_SIGNUP') -ne 'true') { Note 'new sign-ups are not switched off in .env (DISABLE_SIGNUP=true); tell whoever looks after the server' }

$h = Http 'GET' '/auth/v1/health' @{ apikey = $Anon } ''
if ($h.Code -ne 200) { Stop-Here "The system does not answer on $Site (code $($h.Code))." }
Good "the system answers on $Site"

$applied = @((Sql 'SELECT version FROM factory_meta.schema_migrations ORDER BY 1') -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if (-not $script:sqlOk -or $applied.Count -eq 0) { Stop-Here 'The list of database updates could not be read.' }
$files = @(Get-ChildItem (Join-Path $Pkg 'project\supabase\migrations') -Filter '*.sql' | Sort-Object Name)
$todo = @($files | Where-Object { $applied -notcontains $_.Name.Split('_')[0] })
$old = @($todo | Where-Object { $_.Name.Split('_')[0] -le '20261217000002' })
if ($old.Count) { Stop-Here "The database is older than expected: $($old[0].Name) is missing." }
Good "database: $($applied.Count) updates there, $($todo.Count) to add"
$people = Sql "SELECT (SELECT count(*) FROM auth.users) || ' accounts, ' || (SELECT count(*) FROM public.work_orders) || ' reports, ' || (SELECT count(*) FROM public.machines) || ' machines'"
Good $people
$drive = (Get-Item $Deploy).PSDrive
if ($drive.Free -and $drive.Free -lt 2GB) { Stop-Here 'Less than 2 GB free on the disk.' }
if ($CheckOnly) { Write-Host ''; Write-Host 'Everything is ready. Nothing was changed.' -ForegroundColor Green; exit 0 }

# ---------------------------------------------------------------- backup
Step 'Full backup'
$script:backup = Join-Path $Deploy ("backups\before-$Release-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Force $script:backup | Out-Null
docker exec -e "PGPASSWORD=$PgPassword" $Db pg_dump -U postgres -d $PgDb -Fc -Z 6 --no-comments -f /tmp/cmms-before.dump
if ($LASTEXITCODE -ne 0) { Stop-Here 'The backup failed. Nothing was changed.' }
$toc = docker exec $Db pg_restore --list /tmp/cmms-before.dump
if (-not ($toc | Select-String -SimpleMatch 'TABLE DATA public work_orders ')) { Stop-Here 'The backup is not readable. Nothing was changed.' }
docker cp "${Db}:/tmp/cmms-before.dump" (Join-Path $script:backup 'db.dump') | Out-Null
docker exec $Db rm -f /tmp/cmms-before.dump
$size = (Get-Item (Join-Path $script:backup 'db.dump') -ErrorAction SilentlyContinue).Length
if (-not $size) { Stop-Here 'The backup file was not written. Nothing was changed.' }
Copy-Item (Join-Path $Deploy '.env'), (Join-Path $Deploy 'docker-compose.yml') $script:backup
foreach ($d in 'deploy\web-dist', 'deploy\factory', 'supabase', 'web\src') {
  if (Test-Path (Join-Path $Project $d)) { robocopy (Join-Path $Project $d) (Join-Path $script:backup $d) /E /NFL /NDL /NJH /NJS /NP | Out-Null }
}
Good ("saved, {0:N1} MB: {1}" -f ($size / 1MB), $script:backup)

# ---------------------------------------------------------------- trial of the updates
Step 'Trying the database updates, and taking them back'
$lines = Try-Flows $todo
if (-not $script:flowsOk) { Stop-Here 'The trial did not pass (the reason is above), and was taken back. Nothing was changed. If it speaks of a lock, try at a quieter moment; otherwise send the reason.' }
foreach ($n in $script:flowNotes) { Note $n }
Good "all $($todo.Count) go in, and a confirmed flow decides what the next report does ($($lines.Count) checks)"

# ---------------------------------------------------------------- database
Step "Database updates ($($todo.Count))"
foreach ($f in $todo) {
  $version = $f.Name.Split('_')[0]
  # One transaction for each file: it goes in whole or not at all.
  # It waits for a busy table for a while only: the people behind it would wait too.
  $text = "SET LOCAL lock_timeout = '20s';`n" + [IO.File]::ReadAllText($f.FullName).Replace("`r", '') + "`nINSERT INTO factory_meta.schema_migrations(version,name) VALUES ('$version','$($f.Name)');`n"
  Sql $text -OneTransaction | Out-Null
  if (-not $script:sqlOk) { Stop-Here "This database update did not go in: $($f.Name). The ones before it are in, and the old site and app keep working. If the reason above speaks of a lock, start update.ps1 again at a quieter moment: it goes on from here." }
  Good $f.Name
}
if (-not $todo.Count) { Good 'nothing to add' }
Sql "NOTIFY pgrst, 'reload schema';" | Out-Null
Sql 'UPDATE _realtime.tenants SET max_concurrent_users = GREATEST(max_concurrent_users, 1000), max_joins_per_second = GREATEST(max_joins_per_second, 500)' 'supabase_admin' | Out-Null
if ($script:sqlOk) { Good 'live updates for up to 1000 devices' } else { Note 'the limit of live devices was not raised (200 stay possible)' }

# ---------------------------------------------------------------- sign-in lock
Step 'Lock after 5 wrong passwords'
$on = 'GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_ENABLED=true'
if ((docker inspect $Auth | ConvertFrom-Json)[0].Config.Env -contains $on) { Good 'already on' }
else {
  # The service must be able to ask before it is told to: a missing function would keep everyone out.
  $answer = Sql "SELECT CASE WHEN has_function_privilege('supabase_auth_admin', 'public.password_verification_attempt(jsonb)', 'EXECUTE') THEN public.password_verification_attempt('{""user_id"":""00000000-0000-0000-0000-000000000000"",""valid"":true}') ->> 'decision' END"
  if ($answer -ne 'continue') { Stop-Here "The database is not ready for the lock ($answer)." }
  $compose = Join-Path $Deploy 'docker-compose.yml'
  $before = [IO.File]::ReadAllText($compose)
  $after = [regex]::Replace($before, '(?m)^(\s*)#\s*(GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_(?:ENABLED|URI):)', '$1$2')
  if ([regex]::Matches($after, '(?m)^\s*GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_(?:ENABLED|URI):').Count -ne 2) { Note 'the two lines were not found in docker-compose.yml; the lock stays off' }
  else {
    [IO.File]::WriteAllText($compose, $after, $Utf8)
    $composeService = (docker inspect $Auth | ConvertFrom-Json)[0].Config.Labels.'com.docker.compose.service'
    Push-Location $Deploy
    docker compose up -d --no-deps $composeService
    $ok = ($LASTEXITCODE -eq 0) -and (Wait-Healthy $Auth 240)
    if ($ok) { $ok = $false; for ($i = 0; $i -lt 20 -and -not $ok; $i++) { $ok = (Http 'GET' '/auth/v1/health' @{ apikey = $Anon } '').Code -eq 200; if (-not $ok) { Start-Sleep 3 } } }
    if (-not $ok) {
      [IO.File]::WriteAllText($compose, $before, $Utf8)
      docker compose up -d --no-deps $composeService
      Wait-Healthy $Auth 240 | Out-Null
      Pop-Location
      Stop-Here 'The sign-in service did not come back with the lock on, so it was put back as it was. People can sign in.'
    }
    Pop-Location
    Good 'on, and the sign-in service answers'
  }
}

# ---------------------------------------------------------------- mail function
Step 'The server functions'
# The accounts function is read from the project folder, so its new file goes there before the restart.
$adminFile = 'supabase\functions\admin-users\index.ts'
Copy-Item (Join-Path $Pkg "project\$adminFile") (Join-Path $Project $adminFile) -Force
$own = @{ 'daily-report' = @('index.ts', 'smtp.ts', 'html.ts'); 'code-login' = @('index.ts') }
foreach ($name in $own.Keys) {
  docker exec -u 0 $Functions mkdir -p "/home/deno/functions/$name"
  foreach ($f in $own[$name]) { docker cp (Join-Path $Pkg "project\supabase\functions\$name\$f") "${Functions}:/home/deno/functions/$name/$f" | Out-Null }
}
docker restart $Functions | Out-Null
$code = 0
for ($i = 0; $i -lt 30 -and $code -ne 403; $i++) { Start-Sleep -Seconds 2; $code = (Http 'POST' '/functions/v1/daily-report' @{ apikey = $Anon; Authorization = "Bearer $Anon" } '{}').Code }
# Without its own key the function must answer "no": that shows it is there and closed.
if ($code -eq 403) { Good 'daily e-mail: installed (it sends nothing until you switch it on in the admin page)' } else { Note "daily e-mail: it did not answer as expected (code $code). Everything else works without it." }
$byCode = Http 'POST' '/functions/v1/code-login' @{ apikey = $Anon; Authorization = "Bearer $Anon" } '{"code":"0","password":"0"}'
if ($byCode.Code -eq 400) { Good 'sign-in with the employee code: installed' } else { Note "sign-in with the employee code did not answer as expected (code $($byCode.Code)). The old way of signing in still works." }

# ---------------------------------------------------------------- project files
Step 'Project files'
robocopy (Join-Path $Pkg 'project') $Project /E /XF docker-compose.yml .env /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { Stop-Here 'The files could not be copied.' }
# In these folders a file that is gone from the new version must go here too.
foreach ($d in 'web\src', 'mobile\lib', 'mobile\test') { robocopy (Join-Path $Pkg "project\$d") (Join-Path $Project $d) /MIR /NFL /NDL /NJH /NJS /NP | Out-Null }
Good 'copied (.env and docker-compose.yml stay as they are)'

# ---------------------------------------------------------------- accounts
# A package without accounts.json is for a server that already has them.
if (-not $SkipAccounts -and (Test-Path (Join-Path $Pkg 'accounts.json'))) {
  Step 'Missing accounts'
  $list = [IO.File]::ReadAllText((Join-Path $Pkg 'accounts.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
  $have = @((Sql 'SELECT lower(email) FROM auth.users') -split "`n" | ForEach-Object { $_.Trim() })
  $departments = @((Sql 'SELECT code FROM public.factory_departments') -split "`n" | ForEach-Object { $_.Trim() })
  $machines = @((Sql 'SELECT id FROM public.machines') -split "`n" | ForEach-Object { $_.Trim() })
  $newMachines = @($list.machines | Where-Object { $machines -notcontains $_.id -and $departments -contains $_.department })
  if ($newMachines.Count) {
    Sql (($newMachines | ForEach-Object { "INSERT INTO public.machines (id, code, name, department) VALUES ($(Q $_.id), $(Q $_.code), $(Q $_.name), $(Q $_.department)) ON CONFLICT DO NOTHING;" }) -join "`n") -OneTransaction | Out-Null
    if ($script:sqlOk) { Good "machines added: $($newMachines.Count)" } else { Note 'the missing machines could not be added' }
  }
  $new = @($list.users | Where-Object { $have -notcontains $_.email.ToLower() })
  Good "already here and left as they are: $($list.users.Count - $new.Count)"
  # Each person gets their own first password, written only to this file on the server.
  $passwords = Join-Path $Deploy ('first-passwords-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.csv')
  $random = [Security.Cryptography.RandomNumberGenerator]::Create()
  $withPassword = 0
  $made = 0; $failed = @(); $admins = @()
  $adminHeaders = @{ apikey = $Service; Authorization = "Bearer $Service" }
  foreach ($u in $new) {
    $bytes = New-Object byte[] 8; $random.GetBytes($bytes); $password = "$(1 + $bytes[0] % 9)" + (-join ($bytes[1..7] | ForEach-Object { $_ % 10 }))
    if ($u.role -eq 'ADMIN') { $b = New-Object byte[] 12; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); $password = 'Cm1!' + [Convert]::ToBase64String($b).Replace('+', 'x').Replace('/', 'y') }
    $r = Http 'POST' '/auth/v1/admin/users' $adminHeaders (@{ email = $u.email; password = $password; email_confirm = $true; user_metadata = @{ full_name = $u.full_name } } | ConvertTo-Json -Compress)
    if ($r.Code -ne 200) { $failed += "$($u.email) (code $($r.Code))"; continue }
    $id = ($r.Body | ConvertFrom-Json).id
    $extra = '{' + (@($u.extra_departments | Where-Object { $departments -contains $_ }) -join ',') + '}'
    $dep = $null; if ($departments -contains $u.department) { $dep = $u.department }
    $sql = "INSERT INTO public.user_profiles (id, email, full_name, role, department, extra_departments, employee_code, specialty, is_active, must_change_password) VALUES ('$id', $(Q $u.email), $(Q $u.full_name), $(Q $u.role), $(Q $dep), $(Q $extra), $(Q $u.employee_code), $(Q $u.specialty), true, true) ON CONFLICT (id) DO UPDATE SET full_name = EXCLUDED.full_name, role = EXCLUDED.role, department = EXCLUDED.department, extra_departments = EXCLUDED.extra_departments, employee_code = EXCLUDED.employee_code, specialty = EXCLUDED.specialty, is_active = true, must_change_password = true;`n"
    foreach ($f in @($u.factories)) { if ($f) { $sql += "INSERT INTO public.user_factory_access (user_id, factory_code) SELECT '$id', code FROM public.factories WHERE code = $(Q $f) ON CONFLICT DO NOTHING;`n" } }
    foreach ($m in @($u.machines)) { if ($m) { $sql += "INSERT INTO public.user_machine_assignments (user_id, machine_id, kind) SELECT '$id', id, $(Q $m.kind) FROM public.machines WHERE id = $(Q $m.machine_id) ON CONFLICT DO NOTHING;`n" } }
    Sql $sql -OneTransaction | Out-Null
    # Half an account would block the next run: take it back.
    if (-not $script:sqlOk) { Http 'DELETE' "/auth/v1/admin/users/$id" $adminHeaders '' | Out-Null; $failed += $u.email; continue }
    $made++
    if ($u.role -eq 'ADMIN') { $admins += "$($u.email)   password: $password" }
    else {
      # Written one by one, so a stop half-way loses none. The mark at the start lets Excel read Arabic.
      if (-not $withPassword) { [IO.File]::WriteAllText($passwords, "code,name,sign-in,password`r`n", (New-Object System.Text.UTF8Encoding $true)) }
      [IO.File]::AppendAllText($passwords, ('"' + "$($u.employee_code)" + '","' + "$($u.full_name)".Replace('"', '""') + '","' + "$($u.email)" + '","' + $password + '"' + "`r`n"), $Utf8)
      $withPassword++
    }
  }
  Good "created: $made (each with their own first password, changed at the first sign-in)"
  if ($withPassword) { Write-Host "    first passwords: $passwords   <- hand them out, then delete this file" -ForegroundColor Magenta }
  foreach ($a in $admins) { Write-Host "    new admin: $a   <- write it down, it is not shown again" -ForegroundColor Magenta }
  foreach ($f in $failed) { Note "not created: $f" }
}

# ---------------------------------------------------------------- site and app, last: the database is ready for them
Step 'The site and the phone app'
$dist = Join-Path $Deploy 'web-dist'
New-Item -ItemType Directory -Force (Join-Path $dist 'downloads') | Out-Null
robocopy (Join-Path $Pkg 'web-dist') $dist /E /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { Stop-Here 'The site files could not be copied.' }
if ($NoApp) { Note 'the phone app was left as it is (-NoApp), and the phones are told nothing' } else {
  Copy-Item (Join-Path $Pkg 'cmms-mobile.apk') (Join-Path $dist 'downloads\cmms-mobile.apk') -Force
  # What the phones ask for: when this build is newer than theirs they offer the download.
  # The number is read from the app file that is really there, so no phone is offered what it cannot get.
  $served = Join-Path $dist 'downloads\cmms-mobile.apk'
  $told = Join-Path $dist 'downloads\app-version.json'
  if ((Get-FileHash $served).Hash -ne (Get-FileHash (Join-Path $Pkg 'cmms-mobile.apk')).Hash) {
    Note 'NOT OK: the new app file did not replace the old one, so phones were not told. Run the update again.'
  } else {
    $build = Get-ApkBuild $served
    # 1000 and up is a per-processor build; phones would refuse the next normal one.
    if ($build -gt 0 -and $build -lt 1000) {
      # With its size and fingerprint, so that a phone knows when it has all of it.
      $print = (Get-FileHash $served -Algorithm SHA256).Hash.ToLower()
      [IO.File]::WriteAllText($told, ('{"version":"' + $Release + '","build":' + $build + ',"size":' + (Get-Item $served).Length + ',"sha256":"' + $print + '"}'), $Utf8)
      Good "phones are told about version $Release (build $build)"
    } else {
      Remove-Item $told -ErrorAction SilentlyContinue
      Note "the app file has build number '$build', so phones will not be told about this update"
    }
  }
  # One build older, to try the update button with on one phone (prepare.ps1 -TryApp). Gone with the next update.
  $try = Join-Path $dist 'downloads\cmms-try-update.apk'
  Remove-Item $try -ErrorAction SilentlyContinue
  if (Test-Path (Join-Path $Pkg 'cmms-try-update.apk')) { Copy-Item (Join-Path $Pkg 'cmms-try-update.apk') $try; Good "to try the update button on one phone: $Site/downloads/cmms-try-update.apk" }
}
Good 'in place'

# ---------------------------------------------------------------- does it work
Step 'Checking the result'
$script:bad = 0
function Check([bool]$ok, [string]$text) { if ($ok) { Good $text } else { $script:bad++; Note "NOT OK: $text" } }
$entry = [regex]::Match([IO.File]::ReadAllText((Join-Path $Pkg 'web-dist\index.html')), 'assets/index-[^"]+\.js').Value
Check ((Http 'GET' '/' @{} '').Body -like "*$entry*") 'the new site opens'
Check ((Http 'GET' "/$entry" @{} '').Code -eq 200) 'its files arrive'
if (-not $NoApp) {
  $apk = (Get-Item (Join-Path $Pkg 'cmms-mobile.apk')).Length
  try { $len = [long](Invoke-WebRequest "$Site/downloads/cmms-mobile.apk" -Method Head -UseBasicParsing -TimeoutSec 40).Headers.'Content-Length' } catch { $len = 0 }
  Check ($len -eq $apk) 'the new app can be downloaded from the site'
}
Check ((Http 'GET' '/auth/v1/health' @{ apikey = $Anon } '').Code -eq 200) 'sign-in answers'
$s = Http 'GET' '/rest/v1/app_settings?select=key&key=eq.admin_contact_email' @{ apikey = $Anon } ''
Check ($s.Code -eq 200 -and $s.Body -like '*admin_contact_email*') 'the sign-in page can show how to reach the admin'
$s = Http 'GET' '/rest/v1/user_profiles?select=id&limit=1' @{ apikey = $Anon } ''
Check ($s.Code -ge 400 -or $s.Body -eq '[]') 'a stranger cannot read the accounts'
Check ((docker inspect $Auth | ConvertFrom-Json)[0].Config.Env -contains $on) 'accounts lock after wrong passwords'
Check ((Sql 'SELECT count(*) FROM factory_meta.schema_migrations') -ge $files.Count) 'the database is up to date'
$lines = Try-Flows @()
foreach ($l in $lines) { Good $l.Substring(4) }
foreach ($n in $script:flowNotes) { Note $n }
Check $script:flowsOk 'reports, internal stops and new flows follow the flow that is confirmed (tried and taken back, nothing of it stays)'
Good (Sql "SELECT (SELECT count(*) FROM auth.users) || ' accounts, ' || (SELECT count(*) FROM public.work_orders) || ' reports, ' || (SELECT count(*) FROM public.machines) || ' machines'")

Write-Host ''
if ($script:bad) { Write-Host "Finished, but $($script:bad) check(s) above are not OK. Send a picture of this window." -ForegroundColor Yellow }
else { Write-Host "DONE. Version $Release is running." -ForegroundColor Green }
Write-Host "Backup of the old version: $script:backup"
exit $script:bad
