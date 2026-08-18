# 本機架設步驟（Windows）

從一台什麼都沒裝的電腦開始，照著做完就能跑。
每一步都有「怎麼確認裝好了」，卡住時先確認上一步真的過了再往下。

預估時間：安裝約 30 分鐘，模型下載視網速另計（7B 約 3.8GB、13B 約 7.4GB）。

---

## 步驟 0：先撤銷舊的 Gemini 金鑰 ⚠️

原本的 `main.py` 第 573 行有一把明碼的 Google Gemini API key。這份程式碼曾經放在
同學的電腦和學校的機器上，等於已經外流，**放上 GitHub 之前一定要先撤銷**：

1. 前往 https://aistudio.google.com/apikey
2. 找到專案曾使用的那把金鑰（開頭為 `AIzaSy...`，可比對建立時間），刪除
3. 需要的話重新產生一把新的，之後只寫進 `.env`（已被 `.gitignore` 擋住）

新版 `main.py` 已經改成從 `.env` 讀取，程式碼裡不再有金鑰。

---

## 步驟 1：Python 3.11

從 https://www.python.org/downloads/release/python-3119/ 下載
**Windows installer (64-bit)**。

安裝時**務必勾選 `Add python.exe to PATH`**。

> 為什麼指定 3.11：`psycopg2-binary` 和 `bcrypt` 這兩個套件在 3.13 上偶爾沒有預編譯
> 的 wheel，會退回原始碼編譯而失敗。3.11 是最省事的版本。

確認：

```powershell
python --version
# 應顯示 Python 3.11.x
```

---

## 步驟 2：PostgreSQL 16

從 https://www.postgresql.org/download/windows/ 下載 EDB installer。

安裝過程中：

- **設定 postgres 使用者的密碼時，記下來**，等一下要填進 `.env`
- Port 保持預設 `5432`
- 元件全選即可（pgAdmin 4 很好用，建議留著）

確認並建立資料庫：

```powershell
# 若 psql 不在 PATH，完整路徑通常是：
# "C:\Program Files\PostgreSQL\16\bin\psql.exe"

psql -U postgres -c "CREATE DATABASE project_webai;"
# 輸入剛才設定的密碼，看到 CREATE DATABASE 就成功了
```

> 資料表不用自己建。`main.py` 啟動時會呼叫 `Base.metadata.create_all()` 自動建立。

---

## 步驟 3：Ollama + CodeLlama

從 https://ollama.com/download 下載 Windows 版安裝。裝完會常駐在系統匣，
自動監聽 `localhost:11434`。

依你的顯卡 VRAM 選模型：

```powershell
# 8GB VRAM（例如 RTX 3070 / 4060 Ti 8G）— 建議這個，跑得順
ollama pull codellama:7b-instruct

# 12GB 以上（例如 RTX 3060 12G / 4070 以上）— 專題原本用的版本
ollama pull codellama:13b
```

> 13B 的 Q4 量化約 7.4GB，8GB 卡會塞得很緊，一旦溢出到系統記憶體，單次推論會從
> 幾秒變成幾十秒。這個系統一次提交要呼叫模型 3 次（多次取樣），會很有感。
> 先用 7B 把系統跑起來，之後想比較效果再 pull 13B 換 `.env` 一行就好。

確認：

```powershell
ollama list                       # 列出已下載的模型
ollama run codellama:7b-instruct "寫一個 Python 函式回傳兩數之和"
# 有回應就代表模型正常。按 Ctrl+D 離開
```

---

## 步驟 4：編譯器（只批改 Python 的話可跳過）

系統支援 Python / C / C++ / Java。C/C++ 與 Java 需要額外安裝：

**C / C++** — 安裝 MinGW-w64（最簡單的方式是 MSYS2）：

```powershell
winget install MSYS2.MSYS2
# 開啟 MSYS2 終端機執行：
#   pacman -S mingw-w64-ucrt-x86_64-gcc
# 再把 C:\msys64\ucrt64\bin 加入系統 PATH
```

**Java**：

```powershell
winget install Microsoft.OpenJDK.21
```

確認（開一個**新的**終端機，PATH 才會生效）：

```powershell
g++ --version
javac -version
```

---

## 步驟 5：安裝專案依賴

```powershell
cd C:\Users\陳柏升\Desktop\專題\專題\project_webai

python -m venv venv
.\venv\Scripts\Activate.ps1
```

> 如果出現「因為這個系統上已停用指令碼執行」，先執行一次：
> `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`

```powershell
pip install -r requirements.txt
```

---

## 步驟 6：設定 .env

```powershell
copy .env.example .env
notepad .env
```

填入三個必要的值：

| 欄位 | 填什麼 |
|------|--------|
| `DB_PASSWORD` | 步驟 2 設定的 postgres 密碼 |
| `SECRET_KEY` | 執行下面指令產生一串貼上 |
| `OLLAMA_MODEL` | 步驟 3 選的模型，例如 `codellama:7b-instruct` |

```powershell
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

`GEMINI_API_KEY` 可以留空，留空時 Gemini provider 會直接報錯，但 CodeLlama 那條路
不受影響。

---

## 步驟 7：建立示範資料並啟動

```powershell
python seed.py
uvicorn main:app --reload --port 8000
```

看到 `Application startup complete.` 就成功了。
瀏覽器開 http://localhost:8000

| 角色 | 帳號 | 密碼 |
|------|------|------|
| 教師 | `teacher` | `teacher123` |
| 學生 | `student` | `student123` |

登入學生端 → 程式碼繳交 → 選「The 9's」→ 貼上一段 Python → 送出，
應該會跑出測資通過率與 AI 回饋。第一次呼叫模型會比較慢（要載入到 VRAM），
之後就快了。

API 文件在 http://localhost:8000/docs （FastAPI 自動生成，面試時展示很好用）。

---

## 疑難排解

**`AttributeError: module 'bcrypt' has no attribute '__about__'`**
bcrypt 版本太新。`requirements.txt` 已鎖 4.0.1，若還是出現：
`pip install "bcrypt==4.0.1" --force-reinstall`

**`psycopg2.OperationalError: could not connect to server`**
PostgreSQL 服務沒啟動。`services.msc` 找 `postgresql-x64-16` 啟動它，
或確認 `.env` 的 `DB_PASSWORD` 沒打錯。

**`FATAL: database "project_webai" does not exist`**
回步驟 2 執行 `CREATE DATABASE`。

**AI 回饋一直是「（離線模式）模型不可用」**
`call_codellama` 連不到 Ollama。確認：
```powershell
curl http://localhost:11434/api/tags
```
沒回應就是 Ollama 沒開；有回應但模型名稱對不上，檢查 `.env` 的 `OLLAMA_MODEL`
是否跟 `ollama list` 顯示的完全一致（含 tag，例如 `codellama:7b-instruct`）。

**評分很慢（每次 30 秒以上）**
系統預設對每份程式碼呼叫模型 3 次取樣。想加快，可以把 `main.py` 中
`call_llm_multiple(prompt, provider=model, n=3)` 的 `n` 改成 1，
或改用較小的模型。

**`Address already in use` / 埠號被佔用**
`uvicorn main:app --reload --port 8001` 換一個埠。

**終端機中文變成亂碼**
`chcp 65001` 切成 UTF-8。

**找不到 C++ 編譯器**
回步驟 4，並確認裝完後**重開終端機**（PATH 需要重新載入）。

---

## 附錄：搬到 GitHub

```powershell
cd C:\Users\陳柏升\Desktop\專題\專題\project_webai

git init
git add .
git status          # 重要：確認 .env 和 venv/ 沒有出現在清單裡
git commit -m "LLM-based automated code grading system"

git remote add origin https://github.com/<你的帳號>/<repo 名稱>.git
git branch -M main
git push -u origin main
```

推上去之前建議做的事：

1. 在 repo 根目錄開一個 `docs/screenshots/` 資料夾，把專題報告裡那幾張介面截圖
   （程式碼繳交、AI 回饋結果、學習進度、教師端管理）放進去，並在 README 裡插入。
   **履歷上有沒有截圖，差別非常大。**
2. 把報告 PDF 也放進 `docs/`，README 加一行連結
3. GitHub repo 的 About 欄位填一句英文摘要，並加上 topics：
   `fastapi` `llm` `ollama` `codellama` `education` `automated-grading` `postgresql`
