<#
    一鍵架設腳本 — LLM 程式碼評分系統
    用法：在 project_webai 資料夾按右鍵「在終端中開啟」，然後執行
        .\setup.ps1
    重複執行是安全的，已完成的步驟會自動跳過。
#>

param(
    # 跳過 CodeLlama 模型下載。沒有模型系統仍可運作，AI 回饋會顯示離線訊息。
    [switch]$SkipModel
)

$ErrorActionPreference = "Stop"
$ProjectDir = $PSScriptRoot

function Step($n, $msg) { Write-Host "`n[$n] $msg" -ForegroundColor Cyan }
function OK($msg)       { Write-Host "    OK  $msg" -ForegroundColor Green }
function Warn($msg)     { Write-Host "    !!  $msg" -ForegroundColor Yellow }
function Fail($msg)     { Write-Host "`n失敗：$msg" -ForegroundColor Red; exit 1 }
function Has($cmd)      { return [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }

Write-Host "=============================================" -ForegroundColor White
Write-Host " LLM 程式碼評分系統 — 環境架設" -ForegroundColor White
Write-Host "=============================================" -ForegroundColor White
Write-Host " 工作目錄：$ProjectDir"

if (-not (Test-Path (Join-Path $ProjectDir "main.py"))) {
    Fail "找不到 main.py。請把這個腳本放在 project_webai 資料夾裡再執行。"
}

# ---------------------------------------------------------------
Step 1 "檢查 Python"
if (-not (Has "python")) { Fail "找不到 python。請安裝 Python 3.11 並勾選 Add to PATH。" }
$pyver = (python --version 2>&1).ToString()
OK $pyver
if ($pyver -notmatch "3\.(10|11|12)\.") {
    Warn "建議使用 Python 3.10-3.12。3.13 以上可能缺少 psycopg2/bcrypt 的預編譯套件。"
}

# ---------------------------------------------------------------
Step 2 "檢查 / 安裝 PostgreSQL"
$pgRoot = "C:\Program Files\PostgreSQL"
$pgBin  = $null

# 先檢查免安裝版（setup-db.ps1 裝的位置）
if (Test-Path "C:\pgsql\bin\psql.exe") {
    $pgBin = "C:\pgsql\bin"
    OK "偵測到免安裝版 PostgreSQL：$pgBin"
}

if (-not $pgBin -and (Test-Path $pgRoot)) {
    $ver = Get-ChildItem $pgRoot -Directory | Sort-Object Name -Descending | Select-Object -First 1
    if ($ver) {
        $candidate = Join-Path $ver.FullName "bin"
        if (Test-Path (Join-Path $candidate "psql.exe")) { $pgBin = $candidate }
    }
}

if ($pgBin) {
    OK "已安裝：$pgBin"
} else {
    Warn "沒有偵測到 PostgreSQL，準備下載安裝"

    $pgPassword = -join ((65..90) + (97..122) + (48..57) | Get-Random -Count 20 | ForEach-Object { [char]$_ })
    Write-Host "    自動產生的 postgres 密碼：$pgPassword" -ForegroundColor Magenta
    Write-Host "    (等一下會自動寫進 .env，你不用手動記)" -ForegroundColor Magenta

    # EDB 安裝程式不支援含非 ASCII 字元的暫存路徑（使用者名稱是中文時，
    # 它會把 C:\Users\陳柏升\... 讀成 C:\Users\???\... 然後報 Illegal characters in path）。
    # 因此全程改用純英文的 C:\pgtemp 當工作目錄。
    $AsciiTemp = "C:\pgtemp"
    New-Item -ItemType Directory -Force -Path $AsciiTemp | Out-Null

    $pgUrl     = "https://get.enterprisedb.com/postgresql/postgresql-16.15-1-windows-x64.exe"
    $pgInstall = Join-Path $AsciiTemp "postgresql-16.15-1-windows-x64.exe"
    $localCopy = Join-Path $ProjectDir "postgresql-16.15-1-windows-x64.exe"

    # 如果使用者已經自己下載到專案資料夾，直接用
    if (Test-Path $localCopy) {
        OK "找到你手動下載的安裝檔，複製到 $AsciiTemp 後使用"
        Copy-Item $localCopy $pgInstall -Force
    } elseif (Test-Path $pgInstall) {
        OK "$AsciiTemp 已有安裝檔，跳過下載"
    } else {
        # winget 的下載器常被 EDB 的 CDN 擋（403），改用 curl.exe：
        # 它帶瀏覽器 User-Agent、支援續傳（-C -），中斷後重跑會接續而不是重來
        Write-Host "    正在下載 PostgreSQL 安裝檔（約 347MB）..." -ForegroundColor Yellow
        $ProgressPreference = "SilentlyContinue"
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

        $downloaded = $false
        if (Has "curl.exe") {
            & curl.exe -L -C - --retry 3 --retry-delay 2 --fail `
                -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0 Safari/537.36" `
                -o $pgInstall $pgUrl
            if ($LASTEXITCODE -eq 0 -and (Test-Path $pgInstall)) { $downloaded = $true }
        }

        if (-not $downloaded) {
            Warn "curl 下載失敗，改試 Invoke-WebRequest"
            try {
                Invoke-WebRequest -Uri $pgUrl -OutFile $pgInstall -UserAgent "Mozilla/5.0" -UseBasicParsing
                $downloaded = $true
            } catch {
                $downloaded = $false
            }
        }

        if (-not $downloaded) {
            Write-Host ""
            Write-Host "    自動下載被伺服器擋掉了。請用瀏覽器手動下載：" -ForegroundColor Yellow
            Write-Host "      $pgUrl" -ForegroundColor White
            Write-Host "    下載完成後，把那個 .exe 放進這個資料夾：" -ForegroundColor Yellow
            Write-Host "      $ProjectDir" -ForegroundColor White
            Write-Host "    然後重跑本腳本，它會自動接手後面的步驟。" -ForegroundColor Yellow
            Fail "PostgreSQL 安裝檔下載失敗"
        }
        OK "下載完成"
    }

    # 驗證檔案大小，避免用到只下載一半的檔案
    $sizeMB = [math]::Round((Get-Item $pgInstall).Length / 1MB, 1)
    if ($sizeMB -lt 300) {
        Remove-Item $pgInstall -Force -ErrorAction SilentlyContinue
        Fail "安裝檔只有 ${sizeMB}MB，明顯不完整（應約 347MB）。已刪除，請重跑本腳本重新下載。"
    }
    OK "安裝檔大小 ${sizeMB}MB，看起來完整"

    Write-Host "    正在安裝（會跳出 UAC 權限視窗，請按同意；靜默安裝約需 2-5 分鐘）..." -ForegroundColor Yellow

    # 關鍵：安裝程式會繼承這裡的 TEMP/TMP，指到純英文路徑才不會踩到中文使用者名稱的雷
    $oldTemp = $env:TEMP; $oldTmp = $env:TMP
    $env:TEMP = $AsciiTemp; $env:TMP = $AsciiTemp

    $installArgs = "--mode unattended --unattendedmodeui minimal --superpassword `"$pgPassword`" --serverport 5432"
    $proc = Start-Process -FilePath $pgInstall -ArgumentList $installArgs -Verb RunAs -Wait -PassThru
    $code = $proc.ExitCode

    if ($code -ne 0) {
        Warn "靜默安裝回傳代碼 $code，改用圖形介面（安裝精靈即將開啟）"
        Write-Host "      密碼請自己設一個並記住，Port 保持 5432，Stack Builder 取消勾選" -ForegroundColor Yellow
        Start-Process -FilePath $pgInstall -Verb RunAs -Wait
        $script:UsedGuiInstall = $true
    }

    $env:TEMP = $oldTemp; $env:TMP = $oldTmp

    Start-Sleep -Seconds 5
    $ver = Get-ChildItem $pgRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
    if (-not $ver) { Fail "PostgreSQL 安裝後仍找不到。請直接執行 $pgInstall 用圖形介面安裝（記下你設定的密碼），完成後重跑本腳本。" }
    $pgBin = Join-Path $ver.FullName "bin"
    $script:GeneratedPgPassword = $pgPassword
    OK "安裝完成：$pgBin"
}

# 加進本次工作階段的 PATH，並永久寫入使用者 PATH
$env:Path += ";$pgBin"
$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($userPath -notlike "*$pgBin*") {
    [Environment]::SetEnvironmentVariable("Path", "$userPath;$pgBin", "User")
    OK "已把 $pgBin 永久加入 PATH（新開的終端機才會生效）"
}

# ---------------------------------------------------------------
Step 3 "檢查 / 安裝 Ollama"
if (Has "ollama") {
    OK (ollama --version 2>&1).ToString()
} else {
    Warn "沒有偵測到 Ollama，準備安裝"
    if (-not (Has "winget")) { Fail "沒有 winget。請手動安裝：https://ollama.com/download" }
    winget install -e --id Ollama.Ollama --accept-source-agreements --accept-package-agreements
    $env:Path += ";${env:LOCALAPPDATA}\Programs\Ollama"
    Start-Sleep -Seconds 5
    if (-not (Has "ollama")) {
        Warn "安裝完成但這個視窗還讀不到 ollama 指令。請關掉終端機重開，再跑一次本腳本。"
        exit 0
    }
    OK "安裝完成"
}

# ---------------------------------------------------------------
Step 4 "下載 CodeLlama 模型（第一次會花不少時間，約 3.8GB）"
$modelName = "codellama:7b-instruct"
$installed = (ollama list 2>&1 | Out-String)
if ($SkipModel) {
    Warn "依照 -SkipModel 參數略過模型下載"
    Write-Host "      系統仍可啟動，AI 回饋會顯示離線訊息。之後另開視窗執行：" -ForegroundColor DarkGray
    Write-Host "        ollama pull $modelName" -ForegroundColor DarkGray
} elseif ($installed -match [regex]::Escape($modelName)) {
    OK "$modelName 已存在"
} else {
    Write-Host "    正在下載 $modelName ..." -ForegroundColor Yellow
    ollama pull $modelName
    if ($LASTEXITCODE -ne 0) { Fail "模型下載失敗。確認 Ollama 服務有在執行後重試。" }
    OK "下載完成"
}

# ---------------------------------------------------------------
Step 5 "建立 Python 虛擬環境並安裝套件"
$venvPy = Join-Path $ProjectDir "venv\Scripts\python.exe"
if (-not (Test-Path $venvPy)) {
    python -m venv (Join-Path $ProjectDir "venv")
    OK "已建立 venv"
} else {
    OK "venv 已存在"
}
& $venvPy -m pip install --upgrade pip --quiet
& $venvPy -m pip install -r (Join-Path $ProjectDir "requirements.txt") --quiet
if ($LASTEXITCODE -ne 0) { Fail "套件安裝失敗，請把上面的錯誤訊息貼出來。" }
OK "套件安裝完成"

# ---------------------------------------------------------------
Step 6 "建立 .env 設定檔"
$envPath = Join-Path $ProjectDir ".env"
if (Test-Path $envPath) {
    OK ".env 已存在，保留不動"
    $m = Select-String -Path $envPath -Pattern "^DB_PASSWORD=(.*)$" | Select-Object -First 1
    if (-not $m) { Fail ".env 裡找不到 DB_PASSWORD 這一行。請刪除 .env 後重跑本腳本。" }
    $dbPassword = $m.Matches.Groups[1].Value
} else {
    if ($script:GeneratedPgPassword -and -not $script:UsedGuiInstall) {
        $dbPassword = $script:GeneratedPgPassword
    } else {
        Write-Host ""
        $secure = Read-Host "    請輸入你安裝 PostgreSQL 時設定的 postgres 密碼" -AsSecureString
        $dbPassword = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
            [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
    }

    $secretKey = & $venvPy -c "import secrets; print(secrets.token_urlsafe(48))"

    @"
DB_USER=postgres
DB_PASSWORD=$dbPassword
DB_HOST=localhost
DB_PORT=5432
DB_NAME=project_webai

SECRET_KEY=$secretKey

OLLAMA_HOST=http://localhost:11434
OLLAMA_MODEL=$modelName

GEMINI_API_KEY=
"@ | ForEach-Object {
        # 必須是「不含 BOM」的 UTF-8：Set-Content -Encoding UTF8 在 PS 5.1 會加 BOM，
        # 會讓 python-dotenv 把第一個變數名讀成 \ufeffDB_USER
        [System.IO.File]::WriteAllText($envPath, $_, (New-Object System.Text.UTF8Encoding($false)))
    }

    OK "已產生 .env"
}

# ---------------------------------------------------------------
Step 6.5 "確認資料庫正在執行"
if (Test-Path "C:\pgsql\data\PG_VERSION") {
    $pgStatus = & "C:\pgsql\bin\pg_ctl.exe" -D "C:\pgsql\data" status 2>&1 | Out-String
    if ($pgStatus -match "server is running") {
        OK "資料庫執行中"
    } else {
        Warn "資料庫沒在跑，正在啟動"
        New-Item -ItemType Directory -Force -Path "C:\pgsql\log" | Out-Null
        & "C:\pgsql\bin\pg_ctl.exe" -D "C:\pgsql\data" -l "C:\pgsql\log\server.log" -o "-p 5432" start
        Start-Sleep -Seconds 5
        $pgStatus = & "C:\pgsql\bin\pg_ctl.exe" -D "C:\pgsql\data" status 2>&1 | Out-String
        if ($pgStatus -notmatch "server is running") { Fail "資料庫啟動失敗，請看 C:\pgsql\log\server.log" }
        OK "已啟動"
    }
}

# ---------------------------------------------------------------
Step 7 "建立資料庫 project_webai"
$env:PGPASSWORD = $dbPassword
$exists = & (Join-Path $pgBin "psql.exe") -U postgres -h localhost -tAc `
    "SELECT 1 FROM pg_database WHERE datname='project_webai'" 2>&1

if ($exists -match "1") {
    OK "資料庫已存在"
} elseif ($exists -match "password authentication failed") {
    Fail "postgres 密碼不正確。請刪除 .env 後重跑本腳本，並輸入正確的密碼。"
} else {
    & (Join-Path $pgBin "psql.exe") -U postgres -h localhost -c "CREATE DATABASE project_webai;" | Out-Null
    if ($LASTEXITCODE -ne 0) { Fail "建立資料庫失敗。確認 PostgreSQL 服務有在執行（services.msc）。" }
    OK "已建立資料庫"
}
Remove-Item Env:\PGPASSWORD -ErrorAction SilentlyContinue

# ---------------------------------------------------------------
Step 8 "建立資料表與示範資料"
Push-Location $ProjectDir
& $venvPy seed.py
$seedExit = $LASTEXITCODE
Pop-Location
if ($seedExit -ne 0) { Fail "seed.py 執行失敗，請把上面的錯誤訊息貼出來。" }

# ---------------------------------------------------------------
Write-Host "`n=============================================" -ForegroundColor Green
Write-Host " 全部完成" -ForegroundColor Green
Write-Host "=============================================" -ForegroundColor Green
Write-Host ""
Write-Host " 啟動伺服器：" -ForegroundColor White
Write-Host "     .\venv\Scripts\uvicorn.exe main:app --reload --port 8000"
Write-Host ""
Write-Host " 然後開啟：  http://localhost:8000"
Write-Host "     教師  teacher / teacher123"
Write-Host "     學生  student / student123"
Write-Host ""
Write-Host " API 文件：  http://localhost:8000/docs"
Write-Host ""

$ans = Read-Host " 現在就啟動嗎？(Y/n)"
if ($ans -eq "" -or $ans -match "^[Yy]") {
    Push-Location $ProjectDir
    Start-Process "http://localhost:8000"
    & (Join-Path $ProjectDir "venv\Scripts\uvicorn.exe") main:app --reload --port 8000
    Pop-Location
}
