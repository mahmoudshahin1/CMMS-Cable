# Tries prepare.ps1 and update.ps1 on a made-up server: a stand-in for docker, a small web server, folders in TEMP.
# Nothing real is touched. Runs in Windows PowerShell 5.1, the one on the server:  powershell -File package.test.ps1
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$root = Join-Path $env:TEMP ('cmms-package-' + [guid]::NewGuid().ToString('n').Substring(0, 8))
$server = Join-Path $root 'server\cmms'; $deploy = Join-Path $server 'deploy'; $pkg = Join-Path $root 'package'; $keys = Join-Path $root 'keys'
$port = 3499
$ip = @([Net.Dns]::GetHostAddresses([Net.Dns]::GetHostName()) | Where-Object { $_.AddressFamily -eq 'InterNetwork' })[0]; $url = "http://${ip}:$port"
$failed = 0
function Ok([string]$what, [bool]$pass) { if ($pass) { Write-Host "ok   $what" } else { $script:failed++; Write-Host "FAIL $what" -ForegroundColor Red; Write-Host ($script:said | Out-String) } }
function Put([string]$path, [string]$text) { New-Item -ItemType Directory -Force (Split-Path -Parent $path) | Out-Null; [IO.File]::WriteAllText($path, $text) }
function global:New-App([string]$path, [string]$text) {
  Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
  Remove-Item $path -ErrorAction SilentlyContinue
  $zip = [IO.Compression.ZipFile]::Open($path, 'Create')
  $s = $zip.CreateEntry('lib/arm64-v8a/libapp.so').Open(); $b = [Text.Encoding]::ASCII.GetBytes("xx $text yy"); $s.Write($b, 0, $b.Length); $s.Dispose()
  # The smallest manifest in Android's own form that holds a build number: 15.
  $number = @(0, 0, 8, 0, 76, 0, 0, 0) + @(128, 1, 8, 0, 12, 0, 0, 0, 27, 2, 1, 1) + @(2, 1, 16, 0, 56, 0, 0, 0) + @(0) * 16 + @(20, 0, 20, 0, 1, 0, 0, 0, 0, 0, 0, 0) + @(0) * 12 + @(8, 0, 0, 16, 15, 0, 0, 0)
  $s = $zip.CreateEntry('AndroidManifest.xml').Open(); $s.Write([byte[]]$number, 0, $number.Count); $s.Dispose(); $zip.Dispose()
}

# ---- every script must at least be readable by this PowerShell
foreach ($f in Get-ChildItem (Join-Path $repo 'deploy\windows') -Recurse -Filter *.ps1) {
  $errors = $null; [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errors)
  $script:said = $errors; Ok "$($f.Name) can be read" ($errors.Count -eq 0)
}

# ---- the made-up server
Put (Join-Path $deploy '.env') "POSTGRES_PASSWORD=pw`nPOSTGRES_DB=postgres`nANON_KEY=anon.key.here`nSERVICE_ROLE_KEY=s`nSUPABASE_PUBLIC_URL=$url`nDISABLE_SIGNUP=true`n"
Put (Join-Path $deploy 'docker-compose.yml') 'services: {}'
Put (Join-Path $server 'supabase\functions\admin-users\index.ts') 'old'
New-Item -ItemType Directory -Force (Join-Path $deploy 'web-dist\downloads') | Out-Null
New-App (Join-Path $deploy 'web-dist\downloads\cmms-mobile.apk') "old app $url"
foreach ($d in 'web', 'mobile\lib', 'mobile\test', 'supabase\functions', 'deploy\windows', 'deploy\factory') { robocopy (Join-Path $repo $d) (Join-Path $pkg "project\$d") /E /XD node_modules dist build /NFL /NDL /NJH /NJS /NP | Out-Null }
Copy-Item (Join-Path $repo 'mobile\pubspec.yaml') (Join-Path $pkg 'project\mobile'); Copy-Item (Join-Path $repo 'deploy\build-apk.sh') (Join-Path $pkg 'project\deploy')
Put (Join-Path $pkg 'project\supabase\migrations\20261217000002_old.sql') 'SELECT 1;'
Put (Join-Path $pkg 'project\supabase\migrations\20270103000001_new.sql') 'SELECT 2;'
Copy-Item (Join-Path $repo 'deploy\windows\prepare.ps1'), (Join-Path $repo 'deploy\windows\update.ps1') $pkg
Put (Join-Path $keys 'company.jks') 'key'; Put (Join-Path $keys 'key.properties') "storePassword=hidden-word`nkeyPassword=hidden-word`nkeyAlias=cmms`n"

$global:fake = @{ isServer = $true; keyCode = 0; flows = $true; calls = New-Object Collections.ArrayList; sql = ''; ran = New-Object Collections.ArrayList; deploy = $deploy; url = $url }
function global:docker {
  $a = @($args | ForEach-Object { $_ }); [void]$global:fake.calls.Add($a -join ' '); $global:LASTEXITCODE = 0
  $mount = { param($to) foreach ($x in $a) { if ("$x".EndsWith($to)) { return "$x".Substring(0, "$x".Length - $to.Length) } } }
  switch ($a[0]) {
    'version' { 'ok' }
    'info' { '8589934592' }
    'inspect' {
      if (-not $global:fake.isServer) { $global:LASTEXITCODE = 1; return '[]' }
      ConvertTo-Json -Depth 6 @(, @{ State = @{ Running = $true; Health = @{ Status = 'healthy' } }; Config = @{ Env = @('GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_ENABLED=true'); Labels = @{ 'com.docker.compose.project.working_dir' = $global:fake.deploy } } })
    }
    'run' {
      if ($a -contains 'check-key') { if ($env:KEY_ACCEPTED -ne '1') { $global:LASTEXITCODE = $global:fake.keyCode } }
      elseif ($a -contains '/build-site.sh') { $o = & $mount ':/out'; New-Item -ItemType Directory -Force (Join-Path $o 'assets') | Out-Null; [IO.File]::WriteAllText((Join-Path $o 'index.html'), '<script src="/assets/index-abc.js">') }
      elseif ($a -contains '/build-apk.sh') { New-App (Join-Path (& $mount ':/out') 'cmms-mobile.apk') "new app $($env:SUPABASE_URL)"; if ($env:TRY_APP -eq '1') { New-App (Join-Path (& $mount ':/out') 'cmms-try-update.apk') 'one build older' } }
    }
    'cp' {
      if ("$($a[2])" -like '*:/tmp/cmms-update.sql') { $global:fake.sql = [IO.File]::ReadAllText($a[1]) }
      elseif ("$($a[1])" -like '*:/tmp/cmms-before.dump') { [IO.File]::WriteAllText($a[2], 'dump') }
    }
    'exec' {
      if ($a -contains 'pg_restore') { return '1; TABLE DATA public work_orders postgres' }
      if ($a -contains '-c') { return '40 accounts, 12 reports, the last one 2027-01-01' }
      if ($a -notcontains 'psql') { return }
      $q = $global:fake.sql
      if ($q -like '*FLOW CHECK OK*') { if ($global:fake.flows) { 'note the flow X needs a look'; 'ok  one'; 'ok  two'; 'FLOW CHECK OK' } else { $global:LASTEXITCODE = 3 } }
      elseif ($q -like '*schema_migrations ORDER BY*') { '20261217000002' }
      elseif ($q -like '*count(*) FROM factory_meta*') { '99' }
      elseif ($q -like '*INSERT INTO factory_meta*') { [void]$global:fake.ran.Add($q) }
    }
  }
}
$web = Start-Job -ArgumentList $port {
  param($port)
  $l = New-Object Net.HttpListener; $l.Prefixes.Add("http://+:$port/"); $l.Start()
  while ($true) {
    $c = $l.GetContext(); $p = $c.Request.Url.AbsolutePath; $body = '[]'
    if ($p -eq '/stop') { $c.Response.Close(); break }
    if ($p -eq '/functions/v1/daily-report') { $c.Response.StatusCode = 403 } elseif ($p -eq '/functions/v1/code-login') { $c.Response.StatusCode = 400 }
    if ($p -eq '/') { $body = '<script src="/assets/index-abc.js">' } elseif ($p -eq '/rest/v1/app_settings') { $body = '[{"key":"admin_contact_email"}]' }
    $c.Response.ContentType = 'text/html; charset=utf-8'
    $b = [Text.Encoding]::UTF8.GetBytes($body); if ($c.Request.HttpMethod -ne 'HEAD') { $c.Response.OutputStream.Write($b, 0, $b.Length) }; $c.Response.Close()
  }
}
function Run([string]$script, [hashtable]$with) { Write-Host "     $(Get-Date -Format 'HH:mm:ss') $script $($with.Keys -join ' ')"; $global:fake.calls.Clear(); $script:said = & (Join-Path $pkg $script) @with *>&1 | ForEach-Object { "$_" }; $script:code = $LASTEXITCODE }
function Said([string]$text) { [bool]($script:said | Where-Object { $_ -like "*$text*" }) }
function Called([string]$text) { [bool]($global:fake.calls | Where-Object { $_ -like "*$text*" }) }

try {
  $ErrorActionPreference = 'Continue'
  # ---- prepare.ps1
  $global:fake.isServer = $false; Run 'prepare.ps1' @{ CheckOnly = $true }; Ok 'another computer is refused' ($code -eq 1 -and (Said 'not the CMMS server'))
  $global:fake.isServer = $true; Run 'prepare.ps1' @{ CheckOnly = $true; SearchIn = @($keys) }
  Ok 'looking only: finds the key and the address, builds nothing' ($code -eq 0 -and (Said 'company.jks') -and (Said "address in the new app: $url") -and (Said 'ASK THE OWNER') -and (Said '40 accounts') -and -not (Called 'run --rm') -and -not (Test-Path (Join-Path $pkg 'web-dist')))
  Run 'prepare.ps1' @{ SearchIn = @($keys) }; Ok 'it does not choose a key by itself' ($code -eq 1 -and -not (Called 'run --rm'))
  Run 'update.ps1' @{ CheckOnly = $true; Site = "http://localhost:$port" }; Ok 'the update wants a package that is ready' ($code -eq 1 -and (Said 'prepare.ps1 first'))
  Run 'prepare.ps1' @{ NoApp = $true }; Ok 'without the app: the site is built' ($code -eq 0 -and (Test-Path (Join-Path $pkg 'web-dist\index.html')) -and -not (Called 'build-apk.sh'))
  $sha = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes('anon.key.here')); $want = -join ($sha | ForEach-Object { $_.ToString('x2') })
  Ok 'the package is marked with this server''s key' ([IO.File]::ReadAllText((Join-Path $pkg 'server-key.sha256')) -eq $want)
  Run 'update.ps1' @{ CheckOnly = $true; Site = "http://localhost:$port" }; Ok 'without the app file the update says so' ($code -eq 1 -and (Said '-NoApp'))
  $global:fake.keyCode = 3; Run 'prepare.ps1' @{ KeyFile = (Join-Path $keys 'company.jks') }; Ok 'another key is refused before anything is built' ($code -eq 1 -and (Said 'not the key') -and -not (Called 'build-site.sh'))
  Ok 'and no password stays behind' (-not $env:ANDROID_KEYSTORE_PASSWORD -and -not $env:PGPASSWORD)
  Run 'prepare.ps1' @{ KeyFile = (Join-Path $keys 'company.jks'); AcceptKey = $true }; Ok 'on the owner''s word it goes on with another key' ($code -eq 0 -and (Called 'build-site.sh') -and -not $env:KEY_ACCEPTED)
  Remove-Item (Join-Path $pkg 'cmms-mobile.apk')
  $envFile = Join-Path $deploy '.env'; $was = [IO.File]::ReadAllText($envFile); $apk = Join-Path $deploy 'web-dist\downloads\cmms-mobile.apk'
  [IO.File]::WriteAllText($envFile, $was.Replace($url, 'http://192.0.2.1:3400')); New-App $apk 'old app http://192.0.2.1:3400'; $global:fake.keyCode = 0
  Run 'prepare.ps1' @{ KeyFile = (Join-Path $keys 'company.jks') }; Ok 'an address that is another computer''s stops it' ($code -eq 1 -and (Said 'not this computer') -and -not (Called 'build-site.sh'))
  Run 'prepare.ps1' @{ KeyFile = (Join-Path $keys 'company.jks'); AppUrl = "http://localhost:$port" }; Ok 'an address that means the phone itself stops it' ($code -eq 1 -and (Said 'the phone itself'))
  Run 'prepare.ps1' @{ KeyFile = (Join-Path $keys 'company.jks'); AppUrl = "${ip}:$port" }; Ok 'an address without http stops it' ($code -eq 1 -and (Said 'must look like'))
  Run 'prepare.ps1' @{ KeyFile = (Join-Path $keys 'company.jks'); AppUrl = "$url/" }; Ok 'a new address that answers is taken' ($code -eq 0 -and (Said "address in the new app: $url"))
  [IO.File]::WriteAllText($envFile, $was); New-App $apk "old app $url"
  Run 'prepare.ps1' @{ NoApp = $true; CaFile = (Join-Path $keys 'nothing.pem') }; Ok 'a certificate that is not there is said' ($code -eq 1 -and (Said 'nothing.pem'))
  $global:fake.keyCode = 0; Run 'prepare.ps1' @{ KeyFile = (Join-Path $keys 'company.jks'); TryApp = $true }
  Ok 'with the key: the app is built' ($code -eq 0 -and (Test-Path (Join-Path $pkg 'cmms-mobile.apk')))
  Ok 'and the one to try the update button with' ((Test-Path (Join-Path $pkg 'cmms-try-update.apk')) -and -not $env:TRY_APP)
  Ok 'the password is never shown nor in a command' (-not (Called 'hidden-word') -and -not (Said 'hidden-word') -and -not $env:ANDROID_KEYSTORE_PASSWORD)

  # ---- update.ps1
  $site = @{ Site = "http://localhost:$port" }
  Run 'update.ps1' (@{ CheckOnly = $true } + $site); Ok 'the update looks and changes nothing' ($code -eq 0 -and (Said 'Nothing was changed') -and $global:fake.ran.Count -eq 0 -and -not (Called 'pg_dump'))
  $global:fake.flows = $false; Run 'update.ps1' $site; Ok 'a trial that fails stops before the database is changed, after the backup' ($code -eq 1 -and (Called 'pg_dump') -and (Said 'The trial did not pass') -and $global:fake.ran.Count -eq 0)
  $global:fake.flows = $true; $old = (Get-FileHash (Join-Path $deploy 'web-dist\downloads\cmms-mobile.apk')).Hash
  Run 'update.ps1' (@{ NoApp = $true } + $site)
  Ok 'without the app: everything else is in, the old app stays' ($code -eq 0 -and $global:fake.ran.Count -eq 1 -and (Test-Path (Join-Path $deploy 'web-dist\index.html')) -and (Get-FileHash (Join-Path $deploy 'web-dist\downloads\cmms-mobile.apk')).Hash -eq $old -and -not (Test-Path (Join-Path $deploy 'web-dist\downloads\app-version.json')))
  Ok 'what the check says about a flow is passed on' (Said 'the flow X needs a look')
  Ok 'the flow check is run on the finished system' (Said 'follow the flow that is confirmed')
  Run 'update.ps1' $site
  Ok 'with the app: the new one is on the site' ((Get-FileHash (Join-Path $deploy 'web-dist\downloads\cmms-mobile.apk')).Hash -eq (Get-FileHash (Join-Path $pkg 'cmms-mobile.apk')).Hash)
  $told = [IO.File]::ReadAllText((Join-Path $deploy 'web-dist\downloads\app-version.json')) | ConvertFrom-Json; $there = Get-Item (Join-Path $deploy 'web-dist\downloads\cmms-mobile.apk')
  Ok 'the phones are told its version, build, size and fingerprint' ($told.version -match '^\d+\.\d+\.\d+$' -and $told.build -eq 15 -and $told.size -eq $there.Length -and $told.sha256 -ceq (Get-FileHash $there.FullName).Hash.ToLower())
  Ok 'the one to try the update button with can be fetched' (Test-Path (Join-Path $deploy 'web-dist\downloads\cmms-try-update.apk'))
  Ok 'it ends with everything in order but the size of the made-up app' ((Said 'the new site opens') -and (Said 'the database is up to date') -and -not (Said 'NOT OK: the new site') -and -not (Said 'Cannot process'))
  Ok '.env stays as it is' ([IO.File]::ReadAllText((Join-Path $deploy '.env')) -like '*anon.key.here*')
} finally {
  # It waits inside .NET, where Stop-Job does not reach it: asked to end instead.
  try { Invoke-WebRequest "http://localhost:$port/stop" -UseBasicParsing -TimeoutSec 10 | Out-Null } catch { }
  Wait-Job $web -Timeout 20 | Out-Null; Receive-Job $web
  Remove-Item Function:\docker, Function:\New-App
}
if ($failed) { Write-Host "$failed failed" -ForegroundColor Red; exit 1 }
Write-Host 'all passed'; exit 0
