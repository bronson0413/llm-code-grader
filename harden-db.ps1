<#
    把 PostgreSQL 的本機連線認證從 trust 改成 scram-sha-256。

    背景：initdb 預設對本機連線使用 trust 認證，也就是「不驗密碼，誰都能以 postgres 身分連進來」。
    在自己的開發機上不致命，但這是作品集專案，值得處理好。

    安全機制：修改前先備份，改完自動測試連線，測試失敗會自動還原成原本的設定，
    不會把你鎖在資料庫外面。

    用法（一般 PowerShell 視窗即可）：
        powershell -ExecutionPolicy Bypass -File .\harden-db.ps1
#>

$ErrorActionPreference = "Stop"

function OK($m)   { Write-Host "    OK  $m" -ForegroundColor Green }
function Warn($m) { Write-Host "    !!  $m" -ForegroundColor Yellow }
function Fail($m) { Write-Host "`n失敗：$m" -ForegroundColor Red; exit 1 }

$PgBin  = "C:\pgsql\bin"
$PgData = "C:\pgsql\data"
$Hba    = "$PgData\pg_hba.conf"
$Backup = "$PgData\pg_hba.conf.before-scram"

Write-Host "=============================================" -ForegroundColor White
Write-Host " 資料庫認證強化：trust -> scram-sha-256" -ForegroundColor White
Write-Host "=============================================" -ForegroundColor White

if (-not (Test-Path $Hba)) { Fail "找不到 $Hba" }

# 資料庫必須在執行中，否則 reload 與驗證都做不了
$ErrorActionPreference = "Continue"
$pgStatus = & "$PgBin\pg_ctl.exe" -D $PgData status 2>&1 | Out-String
if ($pgStatus -notmatch "server is running") {
    Warn "資料庫沒在執行，正在啟動"
    New-Item -ItemType Directory -Force -Path "C:\pgsql\log" | Out-Null
    & "$PgBin\pg_ctl.exe" -D $PgData -l "C:\pgsql\log\server.log" -o "-p 5432" start 2>&1 | Out-Null
    Start-Sleep -Seconds 6
    $pgStatus = & "$PgBin\pg_ctl.exe" -D $PgData status 2>&1 | Out-String
    if ($pgStatus -notmatch "server is running") {
        $ErrorActionPreference = "Stop"
        Fail "資料庫啟動失敗，請看 C:\pgsql\log\server.log"
    }
    OK "已啟動"
} else {
    OK "資料庫執行中"
}
$ErrorActionPreference = "Stop"

# 讀出 .env 裡的密碼，等一下用它驗證改完後還連得進去
$envFile = Join-Path $PSScriptRoot ".env"
if (-not (Test-Path $envFile)) { Fail "找不到 .env，無法取得資料庫密碼" }
$m = Select-String -Path $envFile -Pattern "^DB_PASSWORD=(.*)$" | Select-Object -First 1
if (-not $m) { Fail ".env 裡沒有 DB_PASSWORD" }
$dbPassword = $m.Matches.Groups[1].Value
if ([string]::IsNullOrWhiteSpace($dbPassword)) { Fail ".env 的 DB_PASSWORD 是空的" }

Write-Host "`n[1] 備份現有設定"
Copy-Item $Hba $Backup -Force
OK "已備份到 $Backup"

Write-Host "`n[2] 檢查目前的認證方式"
$before = Get-Content $Hba
$trustLines = $before | Where-Object { $_ -match "^\s*(host|local)\s" -and $_ -match "\btrust\s*$" }
if (-not $trustLines) {
    OK "已經沒有 trust 認證，不需要修改"
    exit 0
}
$trustLines | ForEach-Object { Write-Host "      $_" -ForegroundColor DarkGray }

Write-Host "`n[3] 改寫為 scram-sha-256"
$after = $before | ForEach-Object {
    if ($_ -match "^\s*#") { $_ }                          # 註解不動
    elseif ($_ -match "^\s*(host|local)\s") { $_ -replace "\btrust\s*$", "scram-sha-256" }
    else { $_ }
}
$after | Set-Content $Hba -Encoding ASCII
OK "已寫入"

Write-Host "`n[4] 重新載入設定"
# 原生指令寫到 stderr 時不應中斷腳本，否則下面的自動還原不會執行
$ErrorActionPreference = "Continue"
& "$PgBin\pg_ctl.exe" -D $PgData reload 2>&1 | Out-Null
Start-Sleep -Seconds 3

Write-Host "`n[5] 驗證：帶密碼應該要連得進去"
$env:PGPASSWORD = $dbPassword
$result = & "$PgBin\psql.exe" -U postgres -h localhost -d project_webai -tAc "SELECT 'auth_ok'" 2>&1 | Out-String
Remove-Item Env:\PGPASSWORD -ErrorAction SilentlyContinue

if ($result -match "auth_ok") {
    OK "帶密碼連線成功"
} else {
    Warn "帶密碼連線失敗，正在還原原本的設定"
    Copy-Item $Backup $Hba -Force
    & "$PgBin\pg_ctl.exe" -D $PgData reload 2>&1 | Out-Null
    Write-Host "      psql 的輸出：$result" -ForegroundColor DarkGray
    Fail "已還原成 trust 認證，資料庫仍可正常使用。可能是 postgres 使用者沒有設定密碼。"
}

Write-Host "`n[6] 驗證：不帶密碼應該要被拒絕"
$env:PGPASSWORD = "definitely-the-wrong-password"
$bad = & "$PgBin\psql.exe" -U postgres -h localhost -d project_webai -tAc "SELECT 1" 2>&1 | Out-String
Remove-Item Env:\PGPASSWORD -ErrorAction SilentlyContinue

if ($bad -match "authentication failed|密码认证失败|password authentication") {
    OK "錯誤密碼已被拒絕，認證確實生效"
} else {
    Warn "錯誤密碼竟然沒有被拒絕，請人工檢查 $Hba"
}

$ErrorActionPreference = "Stop"

Write-Host "`n=============================================" -ForegroundColor Green
Write-Host " 完成" -ForegroundColor Green
Write-Host "=============================================" -ForegroundColor Green
Write-Host ""
Write-Host " 本機連線現在需要密碼驗證（scram-sha-256）。"
Write-Host " 應用程式從 .env 讀密碼，不需要任何改動。"
Write-Host " 原設定備份在：$Backup"
Write-Host ""
