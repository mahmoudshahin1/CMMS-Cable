# Runs a deploy/factory script inside the cmms-toolbox container.
#   .\cmms.ps1 create-admin.sh admin@example.com "System Admin"
#   .\cmms.ps1 backup.sh
$ErrorActionPreference = 'Stop'
if ($args.Count -lt 1) { throw 'Usage: cmms.ps1 <factory-script.sh> [arguments]' }
$script = $args[0]
$rest = @($args | Select-Object -Skip 1)
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

$run = @('run', '--rm', '-i',
    '-v', '/var/run/docker.sock:/var/run/docker.sock',
    '-v', "${root}:/work",
    # backup.sh / restore.sh expect the uploaded files in this folder.
    '-v', 'cmmscable_storage-data:/work/deploy/volumes/storage')
if (-not [Console]::IsInputRedirected) { $run += '-t' }
# Share the API gateway's network so http://127.0.0.1:8000 works in the scripts.
if (docker ps -q --filter 'name=^supabase-envoy$') { $run += @('--network', 'container:supabase-envoy') }

& docker @run cmms-toolbox bash "factory/$script" @rest
exit $LASTEXITCODE
