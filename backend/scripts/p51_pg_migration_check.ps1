#Requires -Version 5.1
<#
.SYNOPSIS
    P5.1 disposable-PostgreSQL migration / RLS / privilege verification.

.DESCRIPTION
    Starts a throw-away PostgreSQL cluster in a unique temp directory on a
    free port, applies all Alembic migrations to a disposable database,
    verifies RLS, privileges, owner access, MFA schema and the migration
    head, then removes the cluster.

    Every external process is bounded by an explicit timeout. psql runs with
    -w (never prompt) and ON_ERROR_STOP=1, plus connect/statement/lock
    timeouts. The script refuses to run against anything that is not
    verifiably disposable (temp data dir, p51_ database name, non-5432 port).

.NOTES
    Never touches the persistent FarmMate database or the running backend.
#>
[CmdletBinding()]
param(
    [string]$Backend = (Split-Path -Parent $PSScriptRoot),
    [string]$WorkRoot = ([System.IO.Path]::GetTempPath()),
    [string]$PgBin = (Join-Path $env:ProgramFiles 'PostgreSQL\18\bin'),
    [int]$Port = 0,
    [string]$DbName = 'p51_sec_mig_test',
    [int]$StartupTimeoutSec = 60,
    [int]$StopTimeoutSec = 30,
    [int]$ConnectTimeoutSec = 10,
    [int]$StatementTimeoutMs = 300000,
    [int]$LockTimeoutMs = 15000,
    [int]$IdleTxTimeoutMs = 60000,
    [int]$MigrationTimeoutSec = 600,
    [string]$ProgressDoc = (Join-Path $WorkRoot 'farmmate-pg-verification.log'),
    [switch]$KeepCluster
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------
# State / helpers
# ---------------------------------------------------------------
$script:RunId = (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + ([guid]::NewGuid().ToString('N').Substring(0, 6))
$script:Work = Join-Path $WorkRoot "p51_pg_$($script:RunId)"
$script:Data = Join-Path $script:Work 'data'
$script:RunDir = Join-Path $script:Work 'logs'
$script:PgLog = Join-Path $script:Work 'postgres.log'
$script:ClusterStarted = $false
$script:Failed = $false
$script:Port = $Port

function Write-Step {
    param([string]$Message)
    Write-Host ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message)
}

function Add-Progress {
    param([string]$Step, [string]$Status, [string]$Detail = '')
    $line = "- [PG] {0}: {1}{2}" -f $Step, $Status, $(if ($Detail) { " - $Detail" } else { '' })
    try {
        Add-Content -LiteralPath $ProgressDoc -Value $line -Encoding UTF8
    }
    catch {
        Write-Warning "Could not update progress doc ${ProgressDoc}: $($_.Exception.Message)"
    }
    Write-Step ("PROGRESS {0} {1} {2}" -f $Step, $Status, $Detail)
}

function Quote-Arg {
    param([string]$Arg)
    if ($null -eq $Arg -or $Arg.Length -eq 0) { return '""' }
    if ($Arg -notmatch '[\s"]') { return $Arg }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    $backslashes = 0
    foreach ($ch in $Arg.ToCharArray()) {
        if ($ch -eq [char]'\') { $backslashes++; continue }
        if ($ch -eq [char]'"') {
            [void]$sb.Append('\' * (2 * $backslashes + 1))
            [void]$sb.Append('"')
            $backslashes = 0
        }
        else {
            if ($backslashes -gt 0) { [void]$sb.Append('\' * $backslashes); $backslashes = 0 }
            [void]$sb.Append($ch)
        }
    }
    if ($backslashes -gt 0) { [void]$sb.Append('\' * (2 * $backslashes)) }
    [void]$sb.Append('"')
    return $sb.ToString()
}

function Invoke-Bounded {
    <#
        Runs an external command with hard timeout and full capture of
        stdout / stderr / exit code. Throws on timeout or non-zero exit
        unless -AllowFailure is given.
    #>
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$Arguments = @(),
        [int]$TimeoutSec = 60,
        [hashtable]$Environment = @{},
        [string]$WorkingDirectory = $null,
        [switch]$AllowFailure
    )

    $safe = ($Label -replace '[^A-Za-z0-9_.-]', '_')
    $outFile = Join-Path $script:RunDir "$safe.out.txt"
    $errFile = Join-Path $script:RunDir "$safe.err.txt"

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = (($Arguments | ForEach-Object { Quote-Arg $_ }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
    foreach ($key in $Environment.Keys) { $psi.EnvironmentVariables[$key] = [string]$Environment[$key] }

    Write-Step ("START {0} (timeout {1}s)" -f $Label, $TimeoutSec)
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    $exited = $proc.WaitForExit($TimeoutSec * 1000)

    if (-not $exited) {
        Write-Step ("TIMEOUT {0} after {1}s - killing process tree {2}" -f $Label, $TimeoutSec, $proc.Id)
        & taskkill.exe /PID $proc.Id /T /F 2>$null | Out-Null
        [void]$proc.WaitForExit(5000)
    }
    else {
        $proc.WaitForExit()
    }

    $stdout = ''
    $stderr = ''
    if ($outTask.Wait(5000)) { $stdout = $outTask.Result }
    if ($errTask.Wait(5000)) { $stderr = $errTask.Result }
    $exitCode = if ($exited) { $proc.ExitCode } else { -1 }

    Set-Content -LiteralPath $outFile -Value $stdout -Encoding UTF8
    Set-Content -LiteralPath $errFile -Value $stderr -Encoding UTF8

    Write-Step ("END {0} exit={1}" -f $Label, $exitCode)
    if (-not $exited) {
        throw "TIMEOUT: '$Label' exceeded ${TimeoutSec}s. Output: $outFile / $errFile"
    }
    if ($exitCode -ne 0 -and -not $AllowFailure) {
        throw "FAILED: '$Label' exit=$exitCode`nSTDOUT:`n$stdout`nSTDERR:`n$stderr`nCaptured: $outFile / $errFile"
    }
    return [pscustomobject]@{
        Label    = $Label
        ExitCode = $exitCode
        StdOut   = $stdout
        StdErr   = $stderr
        OutFile  = $outFile
        ErrFile  = $errFile
    }
}

function Invoke-Psql {
    param([string]$Database, [string]$Sql, [string]$Label)
    $safe = ($Label -replace '[^A-Za-z0-9_.-]', '_')
    $sqlFile = Join-Path $script:RunDir "sql_$safe.sql"
    Set-Content -LiteralPath $sqlFile -Value $Sql -Encoding ASCII
    $envs = @{
        PGCONNECT_TIMEOUT = $ConnectTimeoutSec
        PGOPTIONS         = "-c statement_timeout=$StatementTimeoutMs -c lock_timeout=$LockTimeoutMs -c idle_in_transaction_session_timeout=$IdleTxTimeoutMs"
        PGAPPNAME         = 'p51_verify'
    }
    $timeout = [int]([math]::Ceiling($StatementTimeoutMs / 1000.0) + 15)
    $result = Invoke-Bounded -Label $Label -FilePath (Join-Path $PgBin 'psql.exe') `
        -Arguments @('-w', '-X', '-h', '127.0.0.1', '-p', "$($script:Port)", '-U', 'postgres',
                     '-d', $Database, '-v', 'ON_ERROR_STOP=1', '-Atq', '-f', $sqlFile) `
        -TimeoutSec $timeout -Environment $envs
    return $result.StdOut.Trim()
}

function Get-FreePort {
    $listener = New-Object System.Net.Sockets.TcpListener -ArgumentList @([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $free = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
    $listener.Stop()
    return $free
}

function Assert-DisposableTarget {
    $fullWork = [IO.Path]::GetFullPath($script:Work)
    $fullData = [IO.Path]::GetFullPath($script:Data)
    if (-not $fullData.StartsWith($fullWork, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to run: data directory '$fullData' is not under temp work root '$fullWork'."
    }
    if ($DbName -notmatch '^p51_') {
        throw "Refusing to run: database '$DbName' is not a p51_* disposable database name."
    }
    if ($script:Port -eq 5432) {
        throw 'Refusing to run: port 5432 belongs to the persistent FarmMate instance.'
    }
    foreach ($forbidden in @('D:\Farmate_AI_test_pg', 'C:\Program Files\PostgreSQL')) {
        if ($fullData.StartsWith($forbidden, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Refusing to run: '$fullData' is not a disposable temp cluster."
        }
    }
}

function Stop-DisposableCluster {
    if (-not $script:ClusterStarted) {
        Write-Step 'Cluster was not started; nothing to stop.'
        return
    }
    $pidFile = Join-Path $script:Data 'postmaster.pid'
    try {
        $res = Invoke-Bounded -Label 'I.pg_ctl_stop' -FilePath (Join-Path $PgBin 'pg_ctl.exe') `
            -Arguments @('stop', '-D', $script:Data, '-m', 'fast', '-w', '-t', "$StopTimeoutSec") `
            -TimeoutSec ($StopTimeoutSec + 15) -AllowFailure
        if ($res.ExitCode -ne 0 -and (Test-Path $pidFile)) {
            $postmasterPid = [int](Get-Content -LiteralPath $pidFile -TotalCount 1)
            Write-Step "pg_ctl stop failed; killing disposable postmaster tree $postmasterPid"
            & taskkill.exe /PID $postmasterPid /T /F 2>$null | Out-Null
            Start-Sleep -Seconds 3
        }
    }
    catch {
        Write-Warning "Stop failed: $($_.Exception.Message)"
        if (Test-Path $pidFile) {
            $postmasterPid = [int](Get-Content -LiteralPath $pidFile -TotalCount 1)
            & taskkill.exe /PID $postmasterPid /T /F 2>$null | Out-Null
            Start-Sleep -Seconds 3
        }
    }
    finally {
        $script:ClusterStarted = $false
    }
}

function Remove-DisposableCluster {
    if ($KeepCluster) {
        Write-Step "KeepCluster set; leaving $($script:Work) in place."
        return
    }
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Remove-Item -LiteralPath $script:Work -Recurse -Force -ErrorAction Stop
            Write-Step "Removed disposable work directory $($script:Work)"
            return
        }
        catch {
            Write-Warning "Cleanup attempt $attempt failed: $($_.Exception.Message)"
            Start-Sleep -Seconds 2
        }
    }
    Write-Warning "Could not fully remove $($script:Work); it is a disposable temp directory and can be deleted later."
}

function Assert-Equal {
    param([string]$What, [string]$Expected, [string]$Actual)
    if ($Actual -ne $Expected) {
        throw "ASSERTION FAILED: $What expected '$Expected' but got '$Actual'."
    }
}

# ---------------------------------------------------------------
# Main
# ---------------------------------------------------------------
try {
    New-Item -ItemType Directory -Force -Path $script:Work | Out-Null
    New-Item -ItemType Directory -Force -Path $script:RunDir | Out-Null
    if ($script:Port -eq 0) { $script:Port = Get-FreePort }
    Assert-DisposableTarget

    Write-Step "Run id      : $($script:RunId)"
    Write-Step "Data dir    : $($script:Data)"
    Write-Step "Port        : $($script:Port)"
    Write-Step "Database    : $DbName"
    Write-Step "Backend     : $Backend"
    Add-Progress 'Setup' 'START' "run=$($script:RunId) port=$($script:Port) data=$($script:Data)"

    # ------------------------------------------------------------------
    # A. Start disposable PostgreSQL
    # ------------------------------------------------------------------
    Add-Progress 'A. start disposable PostgreSQL' 'IN PROGRESS'
    $initdb = Invoke-Bounded -Label 'A.initdb' -FilePath (Join-Path $PgBin 'initdb.exe') `
        -Arguments @('-D', $script:Data, '-U', 'postgres', '-A', 'trust', '-E', 'UTF8', '--no-locale') `
        -TimeoutSec 120
    if ($initdb.ExitCode -ne 0) { throw 'initdb failed' }

    $startOptions = "-p $($script:Port) -c listen_addresses=127.0.0.1 -c shared_buffers=32MB -c max_connections=30 -c fsync=off -c full_page_writes=off -c synchronous_commit=off -c log_min_messages=warning -c logging_collector=off"
    $start = Invoke-Bounded -Label 'A.pg_ctl_start' -FilePath (Join-Path $PgBin 'pg_ctl.exe') `
        -Arguments @('start', '-D', $script:Data, '-l', $script:PgLog, '-o', $startOptions, '-w', '-t', "$StartupTimeoutSec") `
        -TimeoutSec ($StartupTimeoutSec + 15)
    $script:ClusterStarted = $true
    if ($start.ExitCode -ne 0) { throw 'pg_ctl start failed' }
    Add-Progress 'A. start disposable PostgreSQL' 'PASSED' "port=$($script:Port)"

    # ------------------------------------------------------------------
    # B. Verify connectivity
    # ------------------------------------------------------------------
    Add-Progress 'B. connectivity' 'IN PROGRESS'
    $conn = Invoke-Psql -Database 'postgres' -Label 'B.connectivity' -Sql @'
SELECT current_database() || '|' || current_user || '|' || current_setting('server_version_num');
SELECT CASE WHEN pg_is_in_recovery() THEN 'recovery' ELSE 'primary' END;
'@
    $connLines = @($conn -split "`r?`n")
    Write-Step "Connectivity: $($connLines -join '; ')"
    if ($connLines[1] -ne 'primary') { throw "Disposable cluster is not accepting writes (state=$($connLines[1]))." }
    if (-not $connLines[0].StartsWith('postgres|postgres|')) { throw "Unexpected connection identity: $($connLines[0])" }
    Add-Progress 'B. connectivity' 'PASSED' $connLines[0]

    # ------------------------------------------------------------------
    # C. Apply migrations
    # ------------------------------------------------------------------
    Add-Progress 'C. apply migrations' 'IN PROGRESS'
    Invoke-Psql -Database 'postgres' -Label 'C.create_roles' -Sql @'
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
END $$;
'@ | Out-Null
    Invoke-Psql -Database 'postgres' -Label 'C.create_database' -Sql "CREATE DATABASE $DbName;" | Out-Null

    # Disposable-target proof before any migration runs.
    $guard = Invoke-Psql -Database $DbName -Label 'C.disposable_guard' -Sql @'
SELECT current_database();
SELECT current_setting('data_directory');
SELECT current_setting('port');
'@
    $guardLines = @($guard -split "`r?`n")
    Assert-Equal 'current_database' $DbName $guardLines[0]
    $guardData = [IO.Path]::GetFullPath($guardLines[1].Replace('/', '\'))
    if (-not $guardData.StartsWith([IO.Path]::GetFullPath($script:Work), [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to migrate: server data_directory '$guardData' is not the disposable cluster."
    }
    Assert-Equal 'server port' "$($script:Port)" $guardLines[2]

    $migrationEnv = @{
        DATABASE_URL      = "postgresql://postgres@127.0.0.1:$($script:Port)/$DbName"
        APP_ENV           = 'test'
        PGCONNECT_TIMEOUT = $ConnectTimeoutSec
        PGOPTIONS         = "-c statement_timeout=$StatementTimeoutMs -c lock_timeout=$LockTimeoutMs"
        PGAPPNAME         = 'p51_alembic'
    }
    $alembic = Invoke-Bounded -Label 'C.alembic_upgrade_head' `
        -FilePath (Join-Path $Backend '.venv\Scripts\python.exe') `
        -Arguments @('-m', 'alembic', 'upgrade', 'head') `
        -TimeoutSec $MigrationTimeoutSec -Environment $migrationEnv -WorkingDirectory $Backend
    Add-Progress 'C. apply migrations' 'PASSED' "alembic exit=$($alembic.ExitCode)"

    # ------------------------------------------------------------------
    # D. Verify RLS policies
    # ------------------------------------------------------------------
    Add-Progress 'D. RLS policies' 'IN PROGRESS'
    $protected = @('users', 'farms', 'ask_fm_messages', 'admin_users', 'admin_recovery_codes',
                   'notification_outbox', 'admin_sessions', 'admin_audit_logs', 'admin_login_attempts',
                   'pincode_locations', 'scheduled_jobs', 'scheduled_job_executions',
                   'email_verification_challenges', 'lgd_import_lock')
    $inList = ($protected | ForEach-Object { "'$_'" }) -join ','
    $rls = Invoke-Psql -Database $DbName -Label 'D.rls_status' -Sql @"
SELECT c.relname || '|rls=' || c.relrowsecurity || '|policies=' || coalesce(p.n, 0)
FROM pg_class c
LEFT JOIN (SELECT tablename, count(*) AS n FROM pg_policies GROUP BY tablename) p
       ON p.tablename = c.relname
WHERE c.relkind = 'r' AND c.relname IN ($inList)
ORDER BY c.relname;
"@
    $rlsRows = @($rls -split "`r?`n" | Where-Object { $_ })
    Write-Step "RLS rows: $($rlsRows -join '; ')"
    $rlsFailures = @()
    foreach ($row in $rlsRows) {
        $parts = $row -split '\|'
        if ($parts[1] -ne 'rls=true') { $rlsFailures += "$($parts[0]) $($parts[1])" }
    }
    $foundTables = @($rlsRows | ForEach-Object { ($_ -split '\|')[0] })
    $missingTables = @($protected | Where-Object { $foundTables -notcontains $_ })
    if ($rlsFailures.Count -gt 0) { throw "RLS not enabled on: $($rlsFailures -join ', ')" }
    if ($missingTables.Count -gt 0) { throw "Expected tables missing after migration: $($missingTables -join ', ')" }
    Add-Progress 'D. RLS policies' 'PASSED' "checked=$($rlsRows.Count) missing=0"

    # ------------------------------------------------------------------
    # E. Verify database privileges
    # ------------------------------------------------------------------
    Add-Progress 'E. privileges' 'IN PROGRESS'
    $priv = Invoke-Psql -Database $DbName -Label 'E.privileges' -Sql @"
WITH t(name) AS (VALUES $(($protected | ForEach-Object { "('$_')" }) -join ',')),
     r(name) AS (VALUES ('anon'), ('authenticated'), ('service_role'))
SELECT t.name || '|' || r.name || '|' ||
       has_table_privilege(r.name, t.name, 'SELECT') || '|' ||
       has_table_privilege(r.name, t.name, 'INSERT') || '|' ||
       has_table_privilege(r.name, t.name, 'UPDATE') || '|' ||
       has_table_privilege(r.name, t.name, 'DELETE')
FROM t CROSS JOIN r
WHERE EXISTS (SELECT 1 FROM pg_class c WHERE c.relname = t.name AND c.relkind = 'r')
ORDER BY t.name, r.name;
"@
    $privRows = @($priv -split "`r?`n" | Where-Object { $_ })
    $privFailures = @()
    foreach ($row in $privRows) {
        $parts = $row -split '\|'
        if (($parts[2..5] | Where-Object { $_ -eq 't' }).Count -gt 0) {
            $privFailures += "$($parts[0])/$($parts[1])"
        }
    }
    if ($privFailures.Count -gt 0) { throw "API roles still hold privileges on: $($privFailures -join ', ')" }
    Add-Progress 'E. privileges' 'PASSED' "checked=$($privRows.Count) violations=0"

    # ------------------------------------------------------------------
    # F. Verify backend owner access
    # ------------------------------------------------------------------
    Add-Progress 'F. backend owner access' 'IN PROGRESS'
    $owner = Invoke-Psql -Database $DbName -Label 'F.owner_access' -Sql @'
SELECT current_user;
SELECT count(*) FROM users;
SELECT count(*) FROM farms;
'@
    $ownerLines = @($owner -split "`r?`n")
    Assert-Equal 'app connection user' 'postgres' $ownerLines[0]
    if ($ownerLines[1] -notmatch '^\d+$') { throw "Owner cannot read users table: $($ownerLines[1])" }
    if ($ownerLines[2] -notmatch '^\d+$') { throw "Owner cannot read farms table: $($ownerLines[2])" }
    Add-Progress 'F. backend owner access' 'PASSED' "users=$($ownerLines[1]) farms=$($ownerLines[2])"

    # ------------------------------------------------------------------
    # G. Verify MFA schema
    # ------------------------------------------------------------------
    Add-Progress 'G. MFA schema' 'IN PROGRESS'
    $mfa = Invoke-Psql -Database $DbName -Label 'G.mfa_schema' -Sql @'
SELECT 'admin_users.' || column_name
FROM information_schema.columns
WHERE table_name = 'admin_users'
  AND column_name IN ('totp_secret_encrypted', 'totp_confirmed_at', 'totp_last_used_step')
ORDER BY column_name;
SELECT 'admin_recovery_codes.' || column_name
FROM information_schema.columns
WHERE table_name = 'admin_recovery_codes'
  AND column_name IN ('admin_user_id', 'code_hash', 'created_at', 'used_at', 'used_ip_hash')
ORDER BY column_name;
SELECT 'constraint.' || conname
FROM pg_constraint
WHERE conname = 'uq_admin_recovery_codes_admin_hash';
SELECT 'index.' || indexname
FROM pg_indexes
WHERE tablename = 'admin_recovery_codes'
ORDER BY indexname;
'@
    $mfaLines = @($mfa -split "`r?`n" | Where-Object { $_ })
    Write-Step "MFA objects: $($mfaLines -join '; ')"
    $expectedMfa = @(
        'admin_users.totp_confirmed_at', 'admin_users.totp_last_used_step', 'admin_users.totp_secret_encrypted',
        'admin_recovery_codes.admin_user_id', 'admin_recovery_codes.code_hash',
        'admin_recovery_codes.created_at', 'admin_recovery_codes.used_at', 'admin_recovery_codes.used_ip_hash',
        'constraint.uq_admin_recovery_codes_admin_hash',
        'index.ix_admin_recovery_codes_admin_used', 'index.ix_admin_recovery_codes_admin_user_id'
    )
    $missingMfa = @($expectedMfa | Where-Object { $mfaLines -notcontains $_ })
    if ($missingMfa.Count -gt 0) { throw "MFA schema objects missing: $($missingMfa -join ', ')" }
    Add-Progress 'G. MFA schema' 'PASSED' "objects=$($expectedMfa.Count)"

    # ------------------------------------------------------------------
    # H. Verify migration head
    # ------------------------------------------------------------------
    Add-Progress 'H. migration head' 'IN PROGRESS'
    $dbVersion = Invoke-Psql -Database $DbName -Label 'H.db_version' -Sql 'SELECT version_num FROM alembic_version;'
    $heads = Invoke-Bounded -Label 'H.alembic_heads' `
        -FilePath (Join-Path $Backend '.venv\Scripts\python.exe') `
        -Arguments @('-m', 'alembic', 'heads') `
        -TimeoutSec 120 -Environment $migrationEnv -WorkingDirectory $Backend
    $headRevisions = @($heads.StdOut -split "`r?`n" | Where-Object { $_ -match '^\S+\s+\(head\)' } | ForEach-Object { ($_ -split '\s+')[0] })
    Write-Step "DB version=$dbVersion alembic heads=$($headRevisions -join ',')"
    if ($headRevisions.Count -ne 1) { throw "Expected exactly one Alembic head, found $($headRevisions.Count): $($headRevisions -join ', ')" }
    Assert-Equal 'migration head' $headRevisions[0] $dbVersion
    Add-Progress 'H. migration head' 'PASSED' "head=$dbVersion"

    # ------------------------------------------------------------------
    # I. Clean up disposable PostgreSQL
    # ------------------------------------------------------------------
    Add-Progress 'I. cleanup' 'IN PROGRESS'
    Stop-DisposableCluster
    Remove-DisposableCluster
    Add-Progress 'I. cleanup' 'PASSED'

    Write-Step 'FINAL RESULT: PASS'
    exit 0
}
catch {
    $script:Failed = $true
    Write-Host ''
    Write-Host "FINAL RESULT: FAIL - $($_.Exception.Message)" -ForegroundColor Red
    Add-Progress 'Run' 'FAILED' $_.Exception.Message
    try {
        Stop-DisposableCluster
        Remove-DisposableCluster
    }
    catch {
        Write-Warning "Cleanup error: $($_.Exception.Message)"
    }
    exit 1
}
