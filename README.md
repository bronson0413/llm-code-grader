# LLM 程式碼自動評分與回饋系統

> 結合「沙盒編譯測試」與「本地大語言模型語意分析」的程式作業評分平台
> 國立臺東大學資訊工程學系 115 學年度資訊專題 · 指導教授：楊弘章

An automated grading platform for programming assignments that pairs traditional
sandboxed compile-and-test verification with a locally-hosted CodeLlama model,
so students get not just Pass/Fail but an explanation of *why* their code is wrong
and how to improve it — without sending any student code to a third-party cloud.

---

## 系統畫面

學生提交程式碼後，系統先在沙盒中跑過所有測資，再把「題目 + 學生程式碼 + 逐筆測資比對結果」
餵給本地 LLM，產生五段式回饋：

![AI 評分與回饋](docs/screenshots/02-ai-feedback.png)

注意回饋的具體程度——模型指出 `sum` 遮蔽了 Python 內建函式、`ct` 命名不夠描述性，
並針對數字求和的寫法提出更 Pythonic 的替代方案。這不是泛泛的「請檢查你的邏輯」，
而是因為 prompt 裡帶了實際執行結果與逐筆測資比對。

<table>
<tr>
<td width="50%"><img src="docs/screenshots/01-submit.png" alt="程式碼繳交"><br><sub><b>程式碼繳交</b>：支援 Python / C / C++ / Java，可貼上或上傳檔案</sub></td>
<td width="50%"><img src="docs/screenshots/03-problem-view.png" alt="題目瀏覽"><br><sub><b>題目瀏覽</b>：題目說明、提示與輸入輸出格式</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/04-submission-history.png" alt="繳交紀錄"><br><sub><b>繳交紀錄</b>：歷次提交的測資通過率與 AI 評語</sub></td>
<td><img src="docs/screenshots/05-progress.png" alt="學習進度"><br><sub><b>學習進度</b>：各題完成度、分數表現與嘗試次數</sub></td>
</tr>
</table>

![教師端作業發布](docs/screenshots/06-teacher-publish.png)

教師端可設定題目描述、標準答案、測資輸入，以及影響 LLM 評分偏好的提示字詞。

---

## 專案背景

程式設計課程的助教批改瓶頸有兩種極端：人工批改品質好但無法規模化；Online Judge
（LeetCode、Codeforces 這類）能規模化，但只回傳「Wrong Answer」，不告訴學生錯在哪。

本系統把兩者接起來：

| 階段 | 做什麼 | 產出 |
|------|--------|------|
| 硬性指標 | 在隔離的 subprocess 沙盒中編譯執行學生程式碼，逐筆比對測資 | 通過率 (Pass/Fail) |
| 軟性指標 | 把「題目描述 + 標準答案 + 學生程式碼 + 逐筆測資比對結果」組成結構化 Prompt 餵給 CodeLlama | 評分 + 優點/缺點/建議 |

關鍵設計是**把執行結果餵回 Prompt**——模型不是憑空猜哪裡錯，而是知道「測資 #2 輸入 150
時學生輸出了什麼、期望是什麼」，因此回饋能落在具體那一行，而不是泛泛而談。

## 系統架構

```
                    ┌──────────────────────────────────────┐
  學生 / 教師  ───▶ │  前端（靜態 HTML + JS，FastAPI 託管） │
                    └──────────────┬───────────────────────┘
                                   │ REST
                    ┌──────────────▼───────────────────────┐
                    │  FastAPI 後端 (main.py)              │
                    │  · JWT 認證 / 教師端與學生端權限分流  │
                    │  · 並發控制：BoundedSemaphore(4)      │
                    └──────┬─────────────────────┬─────────┘
         階段一：程式執行驗證 │                     │ 階段二：LLM 評估
                    ┌──────▼───────┐      ┌──────▼──────────────┐
                    │ Subprocess   │      │ Ollama              │
                    │ 沙盒         │      │ codellama:13b       │
                    │ · Timeout    │      │ （Gemini 可作備援） │
                    │ · 逐筆測資   │      └──────┬──────────────┘
                    └──────┬───────┘             │
                           └──────────┬──────────┘
                              ┌───────▼────────┐
                              │  PostgreSQL    │
                              │  提交/評分紀錄 │
                              └────────────────┘
```

## 技術棧

| 層 | 技術 |
|----|------|
| 後端 | Python 3.11 · FastAPI · SQLAlchemy 2.0 · Uvicorn |
| 資料庫 | PostgreSQL 16 |
| 認證 | JWT (python-jose) + bcrypt |
| LLM | Ollama 本地部署 CodeLlama（Gemini API 作為備援 provider） |
| 沙盒 | subprocess 隔離 + Timeout + 受限權限執行 |
| 前端 | 原生 HTML/CSS/JS（另有一版 Next.js + Tailwind 在 `university-code-evaluation/`） |
| 壓力測試 | Locust |

## 目錄

| 路徑 | 內容 |
|------|------|
| `main.py` | FastAPI 後端（API、編譯執行、LLM 評分） |
| `seed.py` | 建立示範教師、學生帳號與一題範例題目 |
| `frontend/` | 原生 HTML/CSS/JS 前端 |
| `EX/` | 範例題目：題目 PDF、標準答案、評分提示詞、公開與隱藏測資 |
| `examples/submissions/` | 測試評分用的學生程式範例（UVa 10922、498 等） |
| `tests/load/` | Locust 壓力測試腳本 |
| `scripts/` | 開發用小工具（產生測試帳號的 bcrypt 雜湊） |
| `*.ps1` | Windows 上安裝與啟動 PostgreSQL 的腳本，用法見 `SETUP.md` |

## 主要功能

**學生端**
- 程式碼繳交（支援 Python / C / C++ / Java），可貼上或上傳檔案
- 即時看到測資通過率與 AI 回饋（評分／總結／優點／缺點／建議五段式）
- 提交歷史查詢、學習進度儀表板

**教師端**
- 作業發布：題目描述、提示、測資輸入、標準答案、標準解法
- 課程成員管理（新增／匯入／刪除學生，自動產生密碼）
- 作業繳交總覽與歷史紀錄查詢
- **提示詞引導（Prompt Steering）**：教師可為每份作業設定評分指引（例如「本次重點是註解完整度」），指引會動態注入系統提示詞，讓 LLM 的評分偏好跟著課程目標走

## 實作重點

<details>
<summary><b>1. 結構化提示詞建構</b>（<code>build_llm_prompt</code>）</summary>

將題目資訊、標準答案、執行摘要、**逐筆測資比對結果**、學生原始碼封裝成固定模板。
逐筆比對結果是關鍵——它讓模型能精確指出邊界狀況（Edge Case）的錯誤，而不是給出
「建議檢查你的邏輯」這種無效回饋。
</details>

<details>
<summary><b>2. 非結構化輸出的可靠解析</b>（<code>extract_score_from_feedback</code>）</summary>

LLM 回傳的是自然語言，但資料庫需要數值分數。以正則表達式抓取【評分】後的數值，
正則涵蓋括號、冒號、空格的各種變體；再加上 Score Clipping 把結果夾在 0–100，
防止模型幻覺產生超界分數污染統計。
</details>

<details>
<summary><b>3. 多次取樣降低回饋變異</b>（<code>call_llm_multiple</code> + <code>select_most_common_feedback</code>）</summary>

同一份程式碼呼叫模型 3 次，優先選出五個段落標題齊全的回覆，否則取最長的一份。
這是在不 fine-tune 的前提下，用取樣策略換取輸出格式穩定性的折衷做法。
</details>

<details>
<summary><b>4. 沙盒與並發控制</b></summary>

學生程式碼在獨立 subprocess 中執行，設 Timeout（預設 3–5 秒）防止無窮迴圈耗盡 CPU；
`BoundedSemaphore(4)` 限制同時執行的批改任務數，避免多人同時繳交時 GPU 與記憶體被打爆。
</details>

## 快速開始

需要 PostgreSQL、Ollama 與（若要跑 C/C++/Java）對應的編譯器。
詳細的 Windows 安裝步驟與疑難排解請看 **[SETUP.md](SETUP.md)**。

```bash
# 1. 取得原始碼
git clone <your-repo-url>
cd project_webai

# 2. 建立虛擬環境並安裝依賴
python -m venv venv
venv\Scripts\activate          # macOS/Linux: source venv/bin/activate
pip install -r requirements.txt

# 3. 設定環境變數
copy .env.example .env         # macOS/Linux: cp .env.example .env
# 編輯 .env，填入資料庫密碼與 SECRET_KEY

# 4. 建立資料庫
psql -U postgres -c "CREATE DATABASE project_webai;"

# 5. 下載模型
ollama pull codellama:13b      # 8GB VRAM 建議改用 codellama:7b-instruct

# 6. 建立示範資料（教師/學生帳號 + 一題範例）
python seed.py

# 7. 啟動
uvicorn main:app --reload --port 8000
```

開啟 http://localhost:8000 ，用 `teacher / teacher123` 或 `student / student123` 登入。

## 已知限制

誠實記錄，也是後續改進方向：

1. **幻覺風險** — LLM 偶爾會給出過度自信的錯誤建議，教師仍需在最終評分時審核
2. **檢測範圍** — 目前針對語法與基礎演算法，對 GUI 程式或複雜系統架構的檢測能力有限
3. **評估深度** — 目前僅以單一題目做案例分析，缺少跨多份程式碼的評分一致性量化數據
4. **資源分配** — 多人同時繳交時，GPU 與記憶體的排程仍是瓶頸
5. **程式碼組織** — 後端集中在單一 `main.py`（1800+ 行），尚未拆分為 router / service / model 模組

## 未來規劃

- 擴充語言支援（JavaScript、C#）
- 建立教學回饋範本庫，以 RAG 方式約束模型輸出，降低幻覺
- 加入學習歷程追蹤，根據學生歷史表現給出長期學習建議
- 後端模組化重構、補上 pytest 測試

## 團隊

陳柏升（11111131）· 葉耀鈞（11111129）· 蘇聖元（11111128）

---

<sub>本專案為學術用途開發。學生程式碼全程在本地端處理，不上傳至任何雲端服務。</sub>
