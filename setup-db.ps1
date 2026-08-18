<#
    PostgreSQL 免安裝版架設腳本

    為什麼要有這支：EDB 的官方安裝程式在使用者名稱含中文時會失敗
    （它把 C:\Users\陳柏升\... 讀成 C:\Users\???\... 然後報 Illegal characters in path）。
    這支改用官方的免安裝 ZIP 二進位檔，全程在 C:\pgsql 這種純英文路徑下操作，
    不需要系統管理員權限，也不會跳 UAC。

    用法（用一般的 PowerShell 視窗，不要用「以系統管理員身分執行」）：
        powershell -ExecutionPolicy Bypass -File .\setup-db.ps1
#>

$ErrorActionPreference = "Stop"
$ProjectDir = $PSScriptRoot

function Step($n, $msg) { Write-Host "`n[$n] $msg" -ForegroundColor Cyan }
function OK($msg)       { Write-Host "    OK  $msg" -ForegroundColor Green }
function Warn($msg)     { Write-Host "    !!  $msg" -ForegroundColor Yellow }
function Fail($msg)     { Write-Host "`n失敗：$msg" -ForegroundColor Red; exit 1 }

$PgRoot = "C:\pgsql"
$PgBin  = "$PgRoot\bin"
$PgData = "$PgRoot\data"
$DlDir  = "C:\pgtemp"
$Zip    = "$DlDir\postgresql-16.15-1-windows-x64-binaries.zip"
$ZipUrl = "https://get.enterprisedb.com/postgresql/postgresql-16.15-1-windows-x64-binaries.zip"

Write-Host "=============================================" -ForegroundColor White
Write-Host " PostgreSQL 免安裝版架設" -ForegroundColor White
Write-Host "=============================================" -ForegroundColor White

# postgres.exe 拒絕在提升權限的情況下執行，先擋掉
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
           ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($isAdmin) {
    Fail "請用「一般」的 PowerShell 視窗執行，不要用系統管理員身分。PostgreSQL 不允許以管理員權限啟動。"
}

# ---------------------------------------------------------------
Step 1 "下載免安裝二進位檔（約 340MB）"
New-Item -ItemType Directory -Force -Path $DlDir | Out-Null

if ((Test-Path $Zip) -and ((Get-Item $Zip).Length / 1MB) -gt 200) {
    OK "已有下載好的檔案，跳過"
} else {
    $ProgressPreference = "SilentlyContinue"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    & curl.exe -L -C - --retry 3 --retry-delay 2 --fail `
        -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0 Safari/537.36" `
        -o $Zip $ZipUrl
    if ($LASTEXITCODE -ne 0) {
        Write-Host ""
        Write-Host "    自動下載失敗。請用瀏覽器下載這個檔案：" -ForegroundColor Yellow
        Write-Host "      $ZipUrl" -ForegroundColor White
        Write-Host "    存到：$Zip" -ForegroundColor White
        Write-Host "    然後重跑本腳本。" -ForegroundColor Yellow
        Fail "下載失敗"
    }
    OK "下載完成"
}

$sizeMB = [math]::Round((Get-Item $Zip).Length / 1MB, 1)
if ($sizeMB -lt 200) {
    Remove-Item $Zip -Force
    Fail "檔案只有 ${sizeMB}MB，不完整。已刪除，請重跑本腳本。"
}
OK "檔案大小 ${sizeMB}MB"

# ---------------------------------------------------------------
Step 2 "解壓到 $PgRoot"
if (Test-Path $PgBin) {
    OK "$PgRoot 已存在，跳過解壓"
} else {
    # 先看壓縮檔裡最上層是什麼資料夾，不要假設一定叫 pgsql
    $topDir = $null
    if (Get-Command tar.exe -ErrorAction SilentlyContinue) {
        $firstEntry = (& tar.exe -tf $Zip 2>$null | Select-Object -First 1)
        if ($firstEntry) { $topDir = ($firstEntry -split "[/\\]")[0] }
    }
    if ($topDir) { Write-Host "    壓縮檔最上層資料夾：$topDir" -ForegroundColor DarkGray }

    $extractTo = "C:\pgextract"
    if (Test-Path $extractTo) { Remove-Item $extractTo -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Force -Path $extractTo | Out-Null

    Write-Host "    正在解壓（約 1-2 分鐘）..." -ForegroundColor Yellow
    $extracted = $false

    if (Get-Command tar.exe -ErrorAction SilentlyContinue) {
        # -C 明確指定輸出目錄，不依賴當前工作目錄
        & tar.exe -xf $Zip -C $extractTo
        if ($LASTEXITCODE -eq 0) { $extracted = $true }
        else { Warn "tar 解壓失敗（代碼 $LASTEXITCODE），改用 Expand-Archive" }
    }

    if (-not $extracted) {
        try {
            Expand-Archive -Path $Zip -DestinationPath $extractTo -Force
            $extracted = $true
        } catch {
            Fail "解壓失敗：$($_.Exception.Message)"
        }
    }

    # 不管壓縮檔內部結構長怎樣，直接找出 psql.exe 的位置
    $psqlFound = Get-ChildItem $extractTo -Recurse -Filter "psql.exe" -ErrorAction SilentlyContinue |
                 Select-Object -First 1
    if (-not $psqlFound) {
        Write-Host "    解壓後的內容：" -ForegroundColor Yellow
        Get-ChildItem $extractTo | ForEach-Object { Write-Host "      $($_.Name)" }
        Fail "解壓後找不到 psql.exe，壓縮檔可能不完整或結構不符預期"
    }

    # psql.exe 在 <root>\bin\psql.exe，往上兩層就是 PostgreSQL 根目錄
    $srcRoot = Split-Path (Split-Path $psqlFound.FullName -Parent) -Parent
    Write-Host "    找到 PostgreSQL 根目錄：$srcRoot" -ForegroundColor DarkGray

    if (Test-Path $PgRoot) { Remove-Item $PgRoot -Recurse -Force -ErrorAction SilentlyContinue }
    Move-Item -Path $srcRoot -Destination $PgRoot -Force
    Remove-Item $extractTo -Recurse -Force -ErrorAction SilentlyContinue

    if (-not (Test-Path $PgBin)) { Fail "搬移後仍找不到 $PgBin" }
    OK "解壓完成：$PgRoot"
}

# ---------------------------------------------------------------
Step 3 "初始化資料庫叢集"
$pgPassword = "postgres"

if (Test-Path "$PgData\PG_VERSION") {
    OK "資料目錄已初始化，跳過"
} else {
    $pwFile = "$DlDir\pw.txt"
    # 密碼檔必須是不含 BOM 的純文字
    [System.IO.File]::WriteAllText($pwFile, $pgPassword, (New-Object System.Text.UTF8Encoding($false)))

    # 強制 UTF8 + C locale，避免在繁體中文 Windows 上被預設成 Big5 造成編碼問題
    & "$PgBin\initdb.exe" -D $PgData -U postgres --pwfile=$pwFile --encoding=UTF8 --locale=C
    $initExit = $LASTEXITCODE
    Remove-Item $pwFile -Force -ErrorAction SilentlyContinue
    if ($initExit -ne 0) { Fail "initdb 失敗（代碼 $initExit）" }
    OK "初始化完成，postgres 密碼設為：$pgPassword"
}

# ---------------------------------------------------------------
Step 4 "啟動資料庫"
New-Item -ItemType Directory -Force -Path "$PgRoot\log" | Out-Null
$status = & "$PgBin\pg_ctl.exe" -D $PgData status 2>&1 | Out-String

if ($status -match "server is running") {
    OK "資料庫已在執行中"
} else {
    & "$PgBin\pg_ctl.exe" -D $PgData -l "$PgRoot\log\server.log" -o "-p 5432" start
    Start-Sleep -Seconds 5
    $status = & "$PgBin\pg_ctl.exe" -D $PgData status 2>&1 | Out-String
    if ($status -notmatch "server is running") {
        Write-Host ""
        Get-Content "$PgRoot\log\server.log" -Tail 20 -ErrorAction SilentlyContinue
        Fail "資料庫啟動失敗，上面是 log 內容"
    }
    OK "資料庫已啟動（port 5432）"
}

# ---------------------------------------------------------------
Step 5 "建立 project_webai 資料庫"
$env:PGPASSWORD = $pgPassword
$exists = & "$PgBin\psql.exe" -U postgres -h localhost -tAc `
    "SELECT 1 FROM pg_database WHERE datname='project_webai'" 2>&1 | Out-String

if ($exists -match "1") {
    OK "資料庫已存在"
} else {
    & "$PgBin\psql.exe" -U postgres -h localhost -c "CREATE DATABASE project_webai;" | Out-Null
    if ($LASTEXITCODE -ne 0) { Fail "建立資料庫失敗" }
    OK "已建立 project_webai"
}
Remove-Item Env:\PGPASSWORD -ErrorAction SilentlyContinue

# ---------------------------------------------------------------
Step 6 "把 $PgBin 加入 PATH"
$env:Path += ";$PgBin"
$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($userPath -notlike "*$PgBin*") {
    [Environment]::SetEnvironmentVariable("Path", "$userPath;$PgBin", "User")
    OK "已永久加入（新開的終端機才會生效）"
} else {
    OK "已在 PATH 中"
}

# ---------------------------------------------------------------
Step 7 "產生開機後啟動資料庫用的小腳本"
$startScript = Join-Path $ProjectDir "start-db.ps1"
@"
# 電腦重開機後，跑這支把資料庫叫起來
& "$PgBin\pg_ctl.exe" -D "$PgData" -l "$PgRoot\log\server.log" -o "-p 5432" start
"@ | ForEach-Object {
    [System.IO.File]::WriteAllText($startScript, $_, (New-Object System.Text.UTF8Encoding($false)))
}
OK "已產生 start-db.ps1"

# ---------------------------------------------------------------
Write-Host "`n=============================================" -ForegroundColor Green
Write-Host " 資料庫就緒" -ForegroundColor Green
Write-Host "=============================================" -ForegroundColor Green
Write-Host ""
Write-Host "   帳號：postgres" -ForegroundColor White
Write-Host "   密碼：$pgPassword" -ForegroundColor White
Write-Host "   資料庫：project_webai" -ForegroundColor White
Write-Host ""
Write-Host " 接著跑 setup.ps1 完成剩下的步驟（Ollama、模型、venv、種子資料）：" -ForegroundColor White
Write-Host "     powershell -ExecutionPolicy Bypass -File .\setup.ps1"
Write-Host ""
Write-Host " 它問你 postgres 密碼時，輸入：$pgPassword" -ForegroundColor Yellow
Write-Host ""
Write-Host " (電腦重開機後，先跑 .\start-db.ps1 把資料庫叫起來)" -ForegroundColor DarkGray
Write-Host ""
