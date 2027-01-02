# Gets the package ready ON the factory server, before update.ps1: builds the site and the phone app for this
# server, with this server's own address and key. Nothing of the running system is changed by it.
#
#   prepare.ps1 -CheckOnly     only looks: builds nothing, downloads nothing
#   prepare.ps1 -NoApp         the site only: the phones keep the app they have
#   prepare.ps1 -KeyFile <..>  the site and the phone app, signed with the company key
#     -AcceptKey   with it: go on although the key is not that of the app the phones have now, or cannot be
#                  compared. Every phone with another signature has to remove its app first. Only on the owner's word.
#     -TryApp      with it: also an app one build older, to try the update button with on one phone
#     -CaFile <..> the certificate of a firewall that opens https, when downloads fail on certificates
#
# The password of the key is read from a key.properties beside it, or asked for here. It is never shown or saved.
param(
  [switch]$CheckOnly,
  [switch]$NoApp,
  [switch]$AcceptKey,
  [switch]$TryApp,
  [string]$CaFile = '',
  [string]$KeyFile = '',
  [string]$KeyAlias = '',
  # The server's address inside the phone app. Found by itself from .env and the app the phones have now.
  [string]$AppUrl = '',
  [string]$FlutterImage = 'ghcr.io/cirruslabs/flutter:3.50.0',
  [string]$NodeImage = 'node:22-bookworm-slim',
  # Where to look for the key; by default every drive.
  [string[]]$SearchIn = @(),
  [string]$Db = 'supabase-db'
)
$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
$Utf8 = New-Object System.Text.UTF8Encoding $false
$Pkg = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:step = 0
# The only address asked is this computer's own: never through a proxy.
[Net.WebRequest]::DefaultWebProxy = New-Object Net.WebProxy
function Step([string]$text) { $script:step++; Write-Host ''; Write-Host ("[{0}] {1}" -f $script:step, $text) -ForegroundColor Cyan }
function Good([string]$text) { Write-Host "    OK  $text" -ForegroundColor Green }
function Note([string]$text) { Write-Host "    --  $text" -ForegroundColor Yellow }
function Forget-Secrets { foreach ($name in 'ANDROID_KEYSTORE_PASSWORD', 'ANDROID_KEY_PASSWORD', 'KEY_ACCEPTED', 'TRY_APP', 'PGPASSWORD') { Remove-Item "Env:$name" -ErrorAction SilentlyContinue } }
function Stop-Here([string]$text) { Forget-Secrets; Write-Host ''; Write-Host "STOPPED: $text" -ForegroundColor Red; Write-Host 'Nothing of the running system was changed.'; exit 1 }

# Is this text inside the app's own code?
function Get-AppText([string]$apk) {
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [IO.Compression.ZipFile]::OpenRead($apk)
  try {
    $entry = @($zip.Entries | Where-Object { $_.FullName -like 'lib/*/libapp.so' })[0]
    if (-not $entry) { return '' }
    $memory = New-Object IO.MemoryStream
    $stream = $entry.Open(); $stream.CopyTo($memory); $stream.Dispose()
    return [Text.Encoding]::GetEncoding(28591).GetString($memory.ToArray())
  } finally { $zip.Dispose() }
}
function Read-KeyProperties([string]$path) {
  $found = @{}
  foreach ($line in [IO.File]::ReadAllLines($path)) { if ($line -match '^\s*([A-Za-z]+)\s*=\s*(.*?)\s*$') { $found[$Matches[1]] = $Matches[2] } }
  return $found
}

Write-Host 'CMMS: getting the package ready' -ForegroundColor White

# ---------------------------------------------------------------- is this the server
Step 'Looking at this computer'
docker version --format 'ok' | Out-Null
if ($LASTEXITCODE -ne 0) { Stop-Here 'Docker is not running. Is this the CMMS server? If it is, open Docker Desktop and wait until it is ready.' }
$info = docker inspect $Db | ConvertFrom-Json
if (-not $info) { Stop-Here "The database container '$Db' is not on this computer, so this is not the CMMS server. Nothing should be installed here." }
if (@($info)[0].State.Health.Status -ne 'healthy') { Stop-Here "The database is not running well here. Start the system first." }
$Deploy = @($info)[0].Config.Labels.'com.docker.compose.project.working_dir'
if (-not $Deploy -or -not (Test-Path (Join-Path $Deploy '.env'))) { Stop-Here "The project folder was not found ($Deploy)." }
Good "the CMMS is on this computer; its folder: $(Split-Path -Parent $Deploy)"
$envText = [IO.File]::ReadAllText((Join-Path $Deploy '.env')).Replace("`r", '')
function EnvGet([string]$key) { $m = [regex]::Matches($envText, "(?m)^$key=(.*)$"); if ($m.Count) { $m[$m.Count - 1].Groups[1].Value.Trim().Trim('"') } else { '' } }
$Anon = EnvGet 'ANON_KEY'
if (-not $Anon) { Stop-Here 'ANON_KEY is missing in .env.' }
# A developer's computer may run a copy of the system. The name, the addresses and the numbers tell the two apart.
$mine = @([Net.Dns]::GetHostAddresses([Net.Dns]::GetHostName()) | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | ForEach-Object { "$_" })
$env:PGPASSWORD = EnvGet 'POSTGRES_PASSWORD'; $pgDb = EnvGet 'POSTGRES_DB'; if (-not $pgDb) { $pgDb = 'postgres' }
$counts = docker exec -e PGPASSWORD $Db psql -U postgres -d $pgDb -X -t -A -c "SELECT (SELECT count(*) FROM auth.users) || ' accounts, ' || (SELECT count(*) FROM public.work_orders) || ' reports, the last one ' || coalesce((SELECT to_char(max(created_at), 'YYYY-MM-DD') FROM public.work_orders), 'never')"
if (-not $counts) { $counts = 'NO NUMBERS: the accounts and reports could not be counted' }
Note "ASK THE OWNER if this is the real server: computer $([Net.Dns]::GetHostName()), address $($mine -join ', '), with $counts"
foreach ($need in 'project\web\package-lock.json', 'project\mobile\pubspec.yaml', 'project\supabase\migrations', 'project\deploy\factory\flow-check.sql', 'project\deploy\build-apk.sh', 'project\deploy\windows\build-site.sh', 'update.ps1') {
  if (-not (Test-Path (Join-Path $Pkg $need))) { Stop-Here "The package is not complete: $need is missing. Unpack the whole zip again." }
}
Good 'the package is complete'
$memory = [math]::Round([double](docker info --format '{{.MemTotal}}') / 1GB, 1)
if ($memory -ge 6) { Good "memory Docker may use: $memory GB" } else { Note "Docker may use only $memory GB. The phone app needs about 6 GB to build (Docker Desktop, Settings, Resources)." }
$drive = (Get-Item $Pkg).PSDrive
if ($drive.Free) { $free = [math]::Round($drive.Free / 1GB, 1); if ($free -ge 15) { Good "free on the disk: $free GB" } else { Note "only $free GB free on the disk. The tools for the phone app need about 15 GB." } }
foreach ($image in $NodeImage, $FlutterImage) {
  if (docker images -q $image) { Good "already here: $image" } else { Note "will be downloaded from the internet: $image" }
}
$others = @(docker images --format '{{.Repository}}:{{.Tag}}' | Where-Object { $_ -match 'flutter' -and $_ -ne $FlutterImage })
if ($others.Count) { Note "another Flutter image is here, perhaps the one used last time: $($others -join ', ')" }

# ---------------------------------------------------------------- the app the phones have now
Step 'The app the phones have now'
$served = Join-Path $Deploy 'web-dist\downloads\cmms-mobile.apk'
$text = ''
if (Test-Path $served) { Good ("{0:N0} MB, from {1:yyyy-MM-dd}" -f ((Get-Item $served).Length / 1MB), (Get-Item $served).LastWriteTime); $text = Get-AppText $served }
else { $served = ''; Note 'no app file on the site, so the address and the signature cannot be compared' }
if (-not $AppUrl) {
  $public = (EnvGet 'SUPABASE_PUBLIC_URL').TrimEnd('/')
  if (-not $text -or ($public -and $text.Contains($public))) { $AppUrl = $public }
  else {
    $seen = @([regex]::Matches($text, 'https?://(?:192\.168|10|172)\.[0-9.]+(?::\d+)?|https?://CMMS(?::\d+)?') | ForEach-Object { $_.Value } | Select-Object -Unique)
    Note "the address in .env ($public) is not the one in the present app. In the app: $($seen -join ', ')"
    if ($seen.Count -eq 1) { $AppUrl = $seen[0] }
  }
}
$given = $PSBoundParameters.ContainsKey('AppUrl')
$AppUrl = $AppUrl.Trim().TrimEnd('/')
if ($AppUrl -and $AppUrl -cnotmatch '^https?://[A-Za-z0-9.-]+(:\d+)?$') {
  $wrong = "The address must look like http://192.168.1.10:3400 and not like $AppUrl; give it with -AppUrl."
  if ($CheckOnly -or $NoApp) { Note $wrong; $AppUrl = '' } else { Stop-Here $wrong }
}
if ($AppUrl) {
  # The phones must find this computer at that address.
  $at = @(); try { $at = @([Net.Dns]::GetHostAddresses(([Uri]$AppUrl).Host) | ForEach-Object { "$_" }) } catch { }
  $here = [bool]($at | Where-Object { $mine -contains $_ })
  $answer = 0; if ($here -or $given) { try { $answer = [int](Invoke-WebRequest "$AppUrl/auth/v1/health" -Headers @{ apikey = $Anon } -UseBasicParsing -TimeoutSec 15).StatusCode } catch { } }
  $wrong = ''
  if (([Uri]$AppUrl).IsLoopback) { $wrong = "$AppUrl means the phone itself. Give the address the phones use for this computer with -AppUrl." }
  elseif (-not $here -and -not $given) { $wrong = "The phones use $AppUrl, and that is not this computer. Either this is not the real server, or its address changed: then give the new one with -AppUrl." }
  elseif ($answer -ne 200) { $wrong = "The system does not answer at $AppUrl, where the phones would look for it." }
  if ($wrong) { if ($CheckOnly -or $NoApp) { Note $wrong } else { Stop-Here $wrong } }
}
if ($AppUrl) { Good "address in the new app: $AppUrl" } elseif ($NoApp -or $CheckOnly) { Note 'the address for the new app is not known yet: give it with -AppUrl' } else { Stop-Here 'Say which address the phones use: -AppUrl http://...' }

# ---------------------------------------------------------------- the key
Step 'The signing key'
if ($KeyFile) { if (Test-Path $KeyFile) { $KeyFile = (Resolve-Path $KeyFile).Path; Good "given: $KeyFile" } else { Stop-Here "There is no file $KeyFile" } }
elseif (-not $NoApp) {
  Write-Host '    looking on this computer, this may take some minutes'
  if (-not $SearchIn.Count) {
    $SearchIn = @(Get-PSDrive -PSProvider FileSystem | ForEach-Object { Get-ChildItem $_.Root -Directory -Force -ErrorAction SilentlyContinue } |
      Where-Object { $_.Name -notmatch '^(Windows|Program Files.*|ProgramData|\$.*|System Volume Information|Recovery)$' } | ForEach-Object { $_.FullName })
  }
  # A key on a USB stick may lie outside any folder.
  $loose = @(Get-PSDrive -PSProvider FileSystem | ForEach-Object { Get-ChildItem (Join-Path $_.Root '*') -File -Force -Include '*.jks', '*.keystore', 'key.properties' -ErrorAction SilentlyContinue })
  $keys = $loose + @(Get-ChildItem $SearchIn -Recurse -File -Force -Include '*.jks', '*.keystore', 'key.properties' -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\node_modules\\' })
  foreach ($k in $keys) { Good ("found: {0}  ({1:yyyy-MM-dd})" -f $k.FullName, $k.LastWriteTime) }
  if (-not $keys.Count) { Note 'no key on this computer. It may be on the computer where the present app was built.' }
  elseif (-not $CheckOnly) { Stop-Here 'Say which key to use: -KeyFile <path>, or -NoApp for the site alone.' }
  if (-not $CheckOnly) { Stop-Here 'Without the key the phone app cannot be built. Use -NoApp to install the rest; the phones keep the app they have.' }
} else { Note 'not needed: the phones keep the app they have' }

if ($CheckOnly) { Forget-Secrets; Write-Host ''; Write-Host 'Looked only. Nothing was built, downloaded or changed.' -ForegroundColor Green; exit 0 }

$ca = $CaFile; $caArgs = @()
if ($ca -and -not (Test-Path $ca)) { Stop-Here "There is no file $ca" }
if (-not $ca) {
  $ca = EnvGet 'EXTRA_CA_CERT'
  if ($ca) { $beside = Join-Path $Deploy $ca; if (-not (Test-Path $ca) -and (Test-Path $beside)) { $ca = $beside }; if (-not (Test-Path $ca)) { Note "the firewall certificate named in .env is not at $ca; if downloads fail on certificates, give it with -CaFile"; $ca = '' } }
}
if ($ca) { $caArgs = @('-v', "$((Resolve-Path $ca).Path):/etc/cmms-ca.pem:ro"); Good "using the firewall certificate $ca" }

# ---------------------------------------------------------------- the key is the right one, before anything long
if (-not $NoApp) {
  Step 'Is it the right key'
  $beside = Join-Path (Split-Path -Parent $KeyFile) 'key.properties'
  $props = @{}; if (Test-Path $beside) { $props = Read-KeyProperties $beside }
  if (-not $KeyAlias -and $props.keyAlias) { $KeyAlias = $props.keyAlias }
  if ($props.storePassword) { $env:ANDROID_KEYSTORE_PASSWORD = $props.storePassword; $env:ANDROID_KEY_PASSWORD = $props.keyPassword }
  if (-not $env:ANDROID_KEYSTORE_PASSWORD) {
    $secret = Read-Host 'Password of the key' -AsSecureString
    $env:ANDROID_KEYSTORE_PASSWORD = (New-Object Net.NetworkCredential('', $secret)).Password
  }
  if (-not $env:ANDROID_KEY_PASSWORD) { $env:ANDROID_KEY_PASSWORD = $env:ANDROID_KEYSTORE_PASSWORD }
  if ($AcceptKey) { $env:KEY_ACCEPTED = '1' }
  if ($TryApp) { $env:TRY_APP = '1' }
  $env:ANDROID_KEY_ALIAS = $KeyAlias; $env:SUPABASE_URL = $AppUrl; $env:SUPABASE_ANON_KEY = $Anon
  # Names only: docker takes the values from here, so no password stands in a command line.
  $run = @('run', '--rm', '-v', "${KeyFile}:/key:ro", '-v', "$(Join-Path $Pkg 'project\deploy\build-apk.sh'):/build-apk.sh:ro") + $caArgs
  foreach ($name in 'ANDROID_KEYSTORE_PASSWORD', 'ANDROID_KEY_PASSWORD', 'ANDROID_KEY_ALIAS', 'KEY_ACCEPTED', 'TRY_APP', 'SUPABASE_URL', 'SUPABASE_ANON_KEY') { $run += @('-e', $name) }
  if ($served) { $run += @('-v', "${served}:/served.apk:ro") }
  docker @run $FlutterImage bash /build-apk.sh check-key
  $code = $LASTEXITCODE
  if ($code -eq 3) { Stop-Here 'This is not the key of the app the phones have now. Look for the right one, or use -NoApp. -AcceptKey goes on with it, and then every phone must remove its app first.' }
  if ($code -eq 4) { Stop-Here 'The key could not be compared with the present app, and it is not the company key of 30 December 2026. If the owner says it is the right key, add -AcceptKey.' }
  if ($code -ne 0) { Stop-Here "The key could not be checked (code $code); the reason is above." }
  Good 'the key opens'
}

# ---------------------------------------------------------------- build
Step 'Building the site'
$dist = Join-Path $Pkg 'web-dist'
New-Item -ItemType Directory -Force $dist | Out-Null
# 'origin': the site talks to the address it was opened from.
docker run --rm -v "$(Join-Path $Pkg 'project\web'):/src:ro" -v "$(Join-Path $Pkg 'project\deploy\windows\build-site.sh'):/build-site.sh:ro" -v "${dist}:/out" -v 'cmms-npm-cache:/root/.npm' @caArgs `
  -e 'VITE_SUPABASE_URL=origin' -e "VITE_SUPABASE_ANON_KEY=$Anon" $NodeImage sh /build-site.sh
if ($LASTEXITCODE -ne 0 -or -not (Test-Path (Join-Path $dist 'index.html'))) { Stop-Here 'The site was not built; the reason is above.' }
Good 'built'

if (-not $NoApp) {
  Step 'Building the phone app (the first time takes long: it downloads its tools)'
  $out = Join-Path $Pkg 'app-out'
  New-Item -ItemType Directory -Force $out | Out-Null
  docker @run -v "$(Join-Path $Pkg 'project\mobile'):/src:ro" -v "${out}:/out" -v 'cmms-gradle-cache:/root/.gradle' -v 'cmms-pub-cache:/root/.pub-cache' $FlutterImage bash /build-apk.sh
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path (Join-Path $out 'cmms-mobile.apk'))) { Stop-Here 'The phone app was not built; the reason is above.' }
  if (-not (Get-AppText (Join-Path $out 'cmms-mobile.apk')).Contains($AppUrl)) { Stop-Here "The new app does not carry the address $AppUrl." }
  Move-Item (Join-Path $out 'cmms-mobile.apk') (Join-Path $Pkg 'cmms-mobile.apk') -Force
  Good 'built and signed: cmms-mobile.apk'
  $try = Join-Path $Pkg 'cmms-try-update.apk'; Remove-Item $try -ErrorAction SilentlyContinue
  if ($TryApp) {
    if (Test-Path (Join-Path $out 'cmms-try-update.apk')) { Move-Item (Join-Path $out 'cmms-try-update.apk') $try -Force; Good 'for trying the update button on one phone: cmms-try-update.apk' }
    else { Note 'the app for trying the update button was not made; the real one is fine' }
  }
}
Forget-Secrets
# update.ps1 compares this with the server's key, so a package made for another server is refused.
$hash = -join ([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($Anon)) | ForEach-Object { $_.ToString('x2') })
[IO.File]::WriteAllText((Join-Path $Pkg 'server-key.sha256'), $hash, $Utf8)

$app = ''; if ($NoApp) { $app = ' -NoApp' }
Write-Host ''; Write-Host 'The package is ready. Nothing of the running system was changed.' -ForegroundColor Green
Write-Host "Next: update.ps1 -CheckOnly$app, and after the owner's word: update.ps1$app"
