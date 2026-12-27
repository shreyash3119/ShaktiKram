# Called by Start-ShaktiKram.bat using Windows PowerShell 5.1.
$ErrorActionPreference = 'Stop'
$backend = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $backend
$apiDir = Join-Path $backend 'fastapi'
$python = Join-Path $apiDir '.venv\Scripts\python.exe'
$fast = 'http://127.0.0.1:8000'
$status = [ordered]@{
    'Docker engine' = 'Unchecked'
    'Supabase PostgreSQL' = 'Unchecked'
    'Supabase API and authentication' = 'Unchecked'
    'FastAPI reporting server' = 'Unchecked'
    'Tailscale connectivity' = 'Unchecked'
    'Supabase HTTPS' = 'Unchecked'
    'FastAPI HTTPS' = 'Unchecked'
}

function Wait-Ready($probe, $seconds = 40) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        if (& $probe) { return $true }
        Start-Sleep -Seconds 1
    } while ($timer.Elapsed.TotalSeconds -lt $seconds)
    return $false
}

function Read-Endpoint($url, $headers = @{}) {
    try {
        $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 6 -MaximumRedirection 0 -Headers $headers
        $body = $r.Content
        if ($body -is [byte[]]) { $body = [Text.Encoding]::UTF8.GetString($body) }
        return @{ Code = [int]$r.StatusCode; Data = ($body | ConvertFrom-Json) }
    } catch {
        return @{ Code = [int]$_.Exception.Response.StatusCode; Data = $null }
    }
}

function Test-Fast($base) {
    $health = (Read-Endpoint "$base/api/v1/health").Data
    return ($health.application -ceq 'ShaktiKram API' -and $health.status -eq 'healthy')
}

function Test-Gateway($base, [switch]$Remote) {
    $headers = @{}
    foreach ($path in '/auth/v1/health', '/rest/v1/') {
        $r = Read-Endpoint "$base$path" $headers
        if ($r.Code -in 401, 403) {
            # The private route can prove reachability with a gateway challenge.
            # Locally, continue through Kong and verify the upstream service too.
            if ($Remote) { continue }
            Push-Location -LiteralPath $apiDir
            try {
                $key = & $python -c 'from app.core.config import settings; print(settings.SUPABASE_PUBLISHABLE_KEY or str())'
                if ($LASTEXITCODE -ne 0 -or !$key) { return $false }
                $headers = @{ apikey = $key }
            } finally { Pop-Location }
            $r = Read-Endpoint "$base$path" $headers
        }
        if ($r.Code -ne 200) { return $false }
        if ($path -eq '/auth/v1/health' -and $r.Data.name -ne 'GoTrue') { return $false }
        if ($path -eq '/rest/v1/' -and !($r.Data.swagger -or $r.Data.openapi)) { return $false }
    }
    return $true
}

function Test-Database {
    docker exec $db pg_isready -q -h 127.0.0.1 -p 5432 -U postgres *> $null
    if ($LASTEXITCODE -ne 0) { return $false }
    $client = New-Object Net.Sockets.TcpClient
    try { $client.Connect('127.0.0.1', $dbPort); return $true }
    catch { return $false }
    finally { $client.Dispose() }
}

function Start-Supabase {
    # Only operate on the existing project. Starting a brand-new local DB could run seeds.
    $containers = @(docker ps -a --filter "label=com.supabase.cli.project=$project" --format '{{.Names}}')
    $required = @($db, "supabase_kong_$project", "supabase_auth_$project", "supabase_rest_$project")
    foreach ($name in $required) {
        if ($name -notin $containers) { throw "Existing container $name is missing. Check the Docker context and project." }
    }
    $started = $false
    foreach ($name in $required) {
        $running = docker inspect --format '{{.State.Running}}' $name
        if ($LASTEXITCODE -ne 0) { throw "Cannot inspect $name." }
        if ($running -ne 'true') {
            Write-Host "Starting $name ..."
            docker start $name | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "Could not start $name." }
            $started = $true
        }
        if ($name -eq $db) {
            if (!(Wait-Ready { Test-Database } 60)) { throw "PostgreSQL did not become ready on port $dbPort." }
            $status['Supabase PostgreSQL'] = "Ready (127.0.0.1:$dbPort)"
        }
    }
    if ($started) {
        # The CLI can exit early when just the DB is running. Resume existing
        # containers first, and only invoke it against a confirmed running DB.
        $cli = Get-Command supabase.exe,supabase.cmd -ErrorAction SilentlyContinue | Select-Object -First 1
        if (!$cli) { throw 'Supabase CLI is unavailable on PATH.' }
        # Windows PowerShell can turn native stderr (including CLI notices)
        # into terminating errors. Use the exit code and the readiness probes.
        & { $ErrorActionPreference = 'Continue'; & $cli.Source start *> $null }
        if ($LASTEXITCODE -ne 0) { Write-Host 'Supabase CLI returned an error. Checking required services directly.' }
    }
    if (!(Wait-Ready { Test-Gateway $supabase })) { throw 'Kong, Supabase Auth or PostgREST failed its local readiness check.' }
    $status['Supabase API and authentication'] = "Ready ($supabase)"
}

function Start-Reporting {
    if (!(Test-Fast $fast)) {
        if (Get-NetTCPConnection -State Listen -LocalPort 8000 -ErrorAction SilentlyContinue) {
            if (!(Wait-Ready { Test-Fast $fast } 8)) { throw 'Port 8000 is occupied but the ShaktiKram API did not respond.' }
        } else {
            if (!(Test-Path -LiteralPath $python)) { throw 'The existing FastAPI virtual environment is missing.' }
            $console = 'title ShaktiKram FastAPI Reporting Server & .\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000'
            Start-Process -FilePath $env:ComSpec -ArgumentList "/d /k $console" -WorkingDirectory $apiDir -WindowStyle Normal
            if (!(Wait-Ready { Test-Fast $fast })) { throw 'FastAPI did not become ready. Check its console.' }
        }
    }
    if ((Read-Endpoint "$fast/api/v1/health/database").Data.status -ne 'connected') { throw 'FastAPI cannot query its reporting database.' }
    if ((Read-Endpoint "$fast/api/v1/health/auth").Data.status -ne 'ok') { throw 'FastAPI cannot verify sign-in with Supabase Auth.' }
    $status['FastAPI reporting server'] = "Ready ($fast)"
}

function Check-Tailscale {
    $node = tailscale status --json | ConvertFrom-Json
    if ($node.BackendState -ne 'Running' -or !$node.Self.Online) {
        throw "Tailscale state: $($node.BackendState). Connect Tailscale on the laptop and sign in if prompted."
    }
    $status['Tailscale connectivity'] = 'Ready'
    $serve = tailscale serve status --json | ConvertFrom-Json
    $dns = $node.Self.DNSName.TrimEnd('.')
    foreach ($pair in @(@('Supabase HTTPS', $supabase), @('FastAPI HTTPS', $fast))) {
        $label, $target = $pair
        $status[$label] = "Missing verified HTTPS route to $target"
        foreach ($entry in $serve.Web.PSObject.Properties) {
            $url = [uri]("https://" + $entry.Name)
            $proxy = $entry.Value.Handlers.'/'.Proxy
            if (!$proxy -or $proxy.TrimEnd('/') -ne $target -or $url.Host -ne $dns) { continue }
            $port = [string]$url.Port
            if (!$serve.TCP.$port.HTTPS) { continue }
            $base = $url.GetLeftPart([UriPartial]::Authority)
            $ok = if ($label -eq 'Supabase HTTPS') { Test-Gateway $base -Remote } else { Test-Fast $base }
            $status[$label] = if ($ok) { "Ready ($base)" } else { "Unreachable ($base)" }
            if ($ok) { break }
        }
    }
}

$lock = New-Object Threading.Mutex($false, 'Local\ShaktiKramBackendStartup')
$owned = $false
try {
    try { $owned = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
    if (!$owned) { throw 'Another ShaktiKram startup is in progress. Check its window.' }
    $config = Get-Content -Raw -LiteralPath 'supabase/config.toml'
    $project = [regex]::Match($config, '(?m)^project_id\s*=\s*"([\w-]+)"').Groups[1].Value
    function Get-Port($section) {
        $match = [regex]::Match($config, "(?ms)^\[$section\]\s*\r?\n[^\[]*?^port\s*=\s*(\d+)")
        if (!$match.Success) { throw "Missing [$section] port in supabase/config.toml." }
        return [int]$match.Groups[1].Value
    }
    if (!$project) { throw 'Missing Supabase project_id.' }
    $db = "supabase_db_$project"
    $dbPort = Get-Port 'db'
    $supabase = 'http://127.0.0.1:' + (Get-Port 'api')
    $status['Docker engine'] = 'Unavailable. Start Docker Desktop, wait for the engine, then run this launcher again.'
    if (!(Get-Command docker -ErrorAction SilentlyContinue)) { throw 'Docker CLI was not found.' }
    docker info --format '{{.ServerVersion}}' *> $null
    if ($LASTEXITCODE -ne 0) { throw $status['Docker engine'] }
    $status['Docker engine'] = 'Ready'
    Start-Supabase
    try { Start-Reporting } catch { $status['FastAPI reporting server'] = $_.Exception.Message }
    try { Check-Tailscale } catch { Write-Host "Tailscale: $($_.Exception.Message) Check the Tailscale service and sign-in." }
} catch {
    Write-Host $_.Exception.Message
} finally {
    if ($owned) { $lock.ReleaseMutex() }
    $lock.Dispose()
}

Write-Host ''
foreach ($entry in $status.GetEnumerator()) { Write-Host ('{0,-32} {1}' -f $entry.Key, $entry.Value) }
if (@($status.Values | Where-Object { $_ -notlike 'Ready*' }).Count) {
    Write-Host 'Backend readiness is incomplete. Resolve the checks above and run the launcher again.'
    exit 1
}
Write-Host 'Ready for phone synchronization and report generation.'
exit 0
