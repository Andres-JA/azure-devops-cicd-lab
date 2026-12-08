#requires -Version 7.3

param(
    [Parameter(Mandatory)]
    [ValidateSet('start', 'check', 'test', 'stop')]
    [string]$Action,
    [string]$PostgresBin = 'C:\Program Files\PostgreSQL\18\bin'
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = Split-Path -Parent $PSScriptRoot
$local = Join-Path $root '.local'
$data = Join-Path $local 'postgres'
$passwordFile = Join-Path $local 'db-password'
$python = Join-Path $root '.venv\Scripts\python.exe'
$worker = Join-Path $root 'worker\monitor.py'
$pgctl = Join-Path $PostgresBin 'pg_ctl.exe'
$previousPath = $env:PATH
$previousPsycopgImpl = $env:PSYCOPG_IMPL
$previousPassword = $env:DB_PASSWORD
$controlLock = $null

function Set-DatabaseEnvironment {
    $env:DB_HOST = '127.0.0.1'
    $env:DB_PORT = '55432'
    $env:DB_NAME = 'postgres'
    $env:DB_USER = 'cloudpulse'
    $env:DB_PASSWORD = [IO.File]::ReadAllText($passwordFile).Trim()
}

function Invoke-ProjectTests {
    foreach ($directory in @('backend', 'worker')) {
        Push-Location (Join-Path $root $directory)
        try { & $python -m unittest discover -s tests -v }
        finally { Pop-Location }
    }
}

function Get-LocalProcess([string]$Name) {
    $recordPath = Join-Path $local "$Name.json"
    if (Test-Path -LiteralPath $recordPath) {
        $record = Get-Content -Raw -LiteralPath $recordPath | ConvertFrom-Json
        $process = Get-Process -Id $record.Id -ErrorAction SilentlyContinue
        if ($process -and $process.StartTime.ToUniversalTime().Ticks.ToString() -eq $record.Started) {
            return $process
        }
    }
}

function Start-LocalProcess([string]$Name, [string]$Executable, [string[]]$Arguments, [string]$Directory) {
    if (Get-LocalProcess $Name) { return }
    $process = Start-Process -FilePath $Executable -ArgumentList $Arguments -WorkingDirectory $Directory `
        -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput (Join-Path $local "$Name.stdout.log") `
        -RedirectStandardError (Join-Path $local "$Name.stderr.log")
    @{
        Id = $process.Id
        Started = $process.StartTime.ToUniversalTime().Ticks.ToString()
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $local "$Name.json")
}

function Wait-LocalUrl([string]$Url, [string]$Component) {
    for ($attempt = 0; $attempt -lt 24; $attempt++) {
        try {
            Invoke-RestMethod -Uri $Url -TimeoutSec 2 | Out-Null
            return
        } catch {
            if (-not (Get-LocalProcess $Component)) { break }
            Start-Sleep -Milliseconds 500
        }
    }
    throw "No se pudo iniciar $Component. Revisa .local/$Component.stderr.log."
}

function Test-DatabaseRunning {
    if (-not (Test-Path -LiteralPath (Join-Path $data 'PG_VERSION'))) { return $false }
    $PSNativeCommandUseErrorActionPreference = $false
    & $pgctl status -D $data *> $null
    return $LASTEXITCODE -eq 0
}

Push-Location $root
try {
    if ($Action -in 'start', 'stop') {
        New-Item -ItemType Directory -Force -Path $local | Out-Null
        try {
            $controlLock = [IO.File]::Open((Join-Path $local 'control.lock'), 'OpenOrCreate', 'Write', 'None')
        } catch [IO.IOException] {
            throw 'Ya hay una operación de arranque o apagado de CloudPulse en curso, o no se pudo adquirir el bloqueo.'
        }
    }
    $env:PATH = "$PostgresBin;$previousPath"
    $env:PSYCOPG_IMPL = 'python'
    switch ($Action) {
        'start' {
            foreach ($executable in @($pgctl, $python, 'node.exe')) {
                if (-not (Get-Command $executable -ErrorAction SilentlyContinue)) {
                    throw "Falta $executable. Consulta la sección de Windows en README.md."
                }
            }
            if (-not (Test-Path -LiteralPath 'frontend/node_modules/vite/bin/vite.js')) {
                throw 'Instala las dependencias de frontend con npm.cmd --prefix frontend ci.'
            }
            if (-not (Test-Path -LiteralPath (Join-Path $data 'PG_VERSION'))) {
                if (-not (Test-Path -LiteralPath $passwordFile)) {
                    [IO.File]::WriteAllText($passwordFile, [guid]::NewGuid().ToString('N'))
                }
                & (Join-Path $PostgresBin 'initdb.exe') -D $data -U cloudpulse `
                    --auth=scram-sha-256 --encoding=UTF8 --locale=C "--pwfile=$passwordFile" | Out-Null
            }
            Set-DatabaseEnvironment
            if (-not (Test-DatabaseRunning)) {
                $postgresLog = Join-Path $local 'postgres.log'
                $pgArguments = @('start', '-D', ('"{0}"' -f $data), '-l', ('"{0}"' -f $postgresLog),
                    '-o', '"-h 127.0.0.1 -p 55432"', '-w', '-t', '35')
                $pgStarter = Start-Process -FilePath $pgctl -ArgumentList $pgArguments -WindowStyle Hidden `
                    -RedirectStandardOutput (Join-Path $local 'pg_ctl.stdout.log') `
                    -RedirectStandardError (Join-Path $local 'pg_ctl.stderr.log') -PassThru
                if (-not $pgStarter.WaitForExit(40000) -or $pgStarter.ExitCode -ne 0) {
                    throw 'PostgreSQL no arrancó. Revisa .local/postgres.log y .local/pg_ctl.stderr.log.'
                }
            }
            Start-LocalProcess 'api' $python @('-m', 'uvicorn', 'main:app', '--host', '127.0.0.1', '--port', '8000') (Join-Path $root 'backend')
            Wait-LocalUrl 'http://127.0.0.1:8000/health' 'api'
            try {
                Invoke-RestMethod 'http://127.0.0.1:8000/ready' -TimeoutSec 5 | Out-Null
            } catch {
                & $python $worker
                Wait-LocalUrl 'http://127.0.0.1:8000/ready' 'api'
            }
            Start-LocalProcess 'frontend' (Get-Command node.exe).Source @('node_modules/vite/bin/vite.js') (Join-Path $root 'frontend')
            Wait-LocalUrl 'http://127.0.0.1:8080/api/ready' 'frontend'
            Write-Output 'CloudPulse disponible en http://localhost:8080'
        }
        'check' {
            Set-DatabaseEnvironment
            & $python $worker
        }
        'test' { Invoke-ProjectTests }
        'stop' {
            foreach ($component in @('frontend', 'api')) {
                $process = Get-LocalProcess $component
                if ($process) { taskkill.exe /T /F /PID $process.Id | Out-Null }
            }
            if (Test-DatabaseRunning) { & $pgctl stop -D $data -m fast -w | Out-Null }
        }
    }
} finally {
    if ($controlLock) { $controlLock.Dispose() }
    $env:PATH = $previousPath
    $env:PSYCOPG_IMPL = $previousPsycopgImpl
    $env:DB_PASSWORD = $previousPassword
    Pop-Location
}
