# ci-workflows

所有專案共用的 CI。規則只寫在這裡一份，每個專案只要一個 6 行左右的 `ci.yml` 來呼叫它，改這裡就等於改全部專案。

設計原則：**輕量化、依專案內容自動決定要跑什麼、不綁定特定 SDD 工具。**

## 內容

| 檔案 | 用途 |
|---|---|
| `.github/workflows/node-ci.yml` | 主要 CI：detect → check / db / e2e / security / codeql |
| `.github/workflows/dependabot-automerge.yml` | Dependabot PR 分流：小更新自動合併，大更新留給人審 |
| `.github/workflows/self-check.yml` | 這個 repo 自己的檢查（actionlint） |
| `templates/ci.yml` | 專案端的呼叫範本 |
| `templates/dependabot.side.yml` / `dependabot.production.yml` | 專案端的 Dependabot 設定範本 |
| `scripts/protect-main.sh` | 一鍵設定專案的 branch protection 與 auto-merge |

## CI 會跑什麼

```
detect ─┬─ check ──── e2e
        ├─ db
        ├─ security
        └─ codeql
```

| Job | 什麼時候跑 | 做什麼 |
|---|---|---|
| `detect` | 每次 | 讀 `package.json` 和專案資料夾，決定下面要跑哪些 job |
| `check` | 每次（必備） | `npm run check`；有 `openspec/` 才跑 `openspec validate`；`npm audit`（只擋 high、只看 production 依賴） |
| `db` | 有 `check:db` script | 啟動 Postgres，跑 `npm run check:db` |
| `e2e` | 有 `test:e2e` script | Playwright。side 只跑 `@smoke`、失敗才上傳報告（保留 7 天）；production 跑全部、一律上傳報告（保留 30 天）並寫入 Job Summary。專案也有 `check:db` 時會一起啟動 Postgres |
| `security` | 每次 | Semgrep。PR 時只回報這次新增的問題 |
| `codeql` | production **且** public repo | CodeQL（private repo 需要付費方案，所以不跑） |

被跳過的 job 會顯示 skipped，GitHub 把它當作通過。

## 專案要遵守的約定

所有判斷都看專案的 `package.json`：

```jsonc
{
  "qa": { "tier": "side" },              // side 或 production，沒寫就當 side
  "scripts": {
    "check": "tsc --noEmit && eslint . && vitest run",   // 必備
    "check:db": "...",                    // 有資料庫才放：migration 檢查 + 需要 DB 的測試
    "test:e2e": "playwright test"         // 有 Playwright 才放
  }
}
```

- **`check`**：必備，沒有的話 detect 會直接報錯。內容由專案自己決定，純前端可以只放 tsc、eslint、vitest。
- **`check:db`**：TypeORM 專案可以這樣寫：
  ```json
  "check:db": "typeorm-ts-node-commonjs migration:run -d src/data-source.ts && typeorm-ts-node-commonjs migration:generate src/migrations/Check --check -d src/data-source.ts && vitest run --project integration"
  ```
  CI 會提供這些環境變數，專案的 data source 擇一使用即可：
  `DATABASE_URL`、`DB_HOST`、`DB_PORT`、`DB_USERNAME`、`DB_PASSWORD`、`DB_DATABASE`
- **`test:e2e`**：必須直接是 `playwright test`，因為 side 模式會在後面接 `--grep @smoke`。重要流程的測試名稱或 tag 加上 `@smoke`。
- **`openspec validate`**：不需要設定，有 `openspec/` 資料夾就會跑。

本機想跟 CI 跑一樣的檢查：

```bash
npm run check && npm run check:db --if-present
```

## 第一次設定（只要做一次）

1. 在 GitHub 建立 `ci-workflows` repo，把這些檔案推上去：
   ```bash
   cd ci-workflows
   git remote add origin git@github.com:zooroy/ci-workflows.git
   git push -u origin main
   ```
2. 打上版本 tag：
   ```bash
   git tag v1 && git push origin v1
   ```
3. 如果 repo 是 **private**：到 Settings → Actions → General → **Access**，選擇允許你帳號底下的其他 repo 使用。設成 public 就不用這一步。

## 新專案怎麼接

1. 複製 `templates/ci.yml` 到專案的 `.github/workflows/ci.yml`。
2. 依 tier 複製 `templates/dependabot.side.yml` 或 `dependabot.production.yml` 到專案的 `.github/dependabot.yml`。
3. 在 `package.json` 加上 `qa.tier` 和需要的 scripts。
4. 第一次 PR 跑過 CI 之後（GitHub 要看過這些 check 名稱才能設定），執行：
   ```bash
   ./scripts/protect-main.sh zooroy/your-project
   ```

設定 required checks 時，名稱是 `ci / check`、`ci / db`、`ci / e2e`、`ci / security`，也就是「呼叫端 job 名 / 這裡的 job 名」。

## 改版方式

| 改動 | 做法 |
|---|---|
| 小改動（加 cache、修 bug、更新 action 版本） | 合併到 main 後移動 `v1` tag：`git tag -f v1 && git push -f origin v1`，所有專案下次跑 CI 就會用到 |
| 破壞性改動（例如新增必備 script） | 打 `v2` tag，各專案準備好再把 `@v1` 改成 `@v2` |

## 已知限制

- **Free 方案的 private repo 不能設定 branch protection**：auto-merge 必須搭配 required checks 才有意義，所以需要 public repo 或 GitHub Pro。
- **Dependabot auto-merge 不會觸發 main 上的 workflow**：用 `GITHUB_TOKEN` 合併的 commit 不會觸發其他 workflow。如果 merge 後還需要跑 workflow，請建立 fine-grained PAT（Contents 和 Pull requests 讀寫），以 `AUTOMERGE_TOKEN` 的名稱放進專案的 **Dependabot secrets**。用 Vercel 這類部署平台的 git 整合則不受影響。
- **Dependabot PR 拿不到一般的 Actions secrets**：e2e 需要的 key 也要放一份到 Dependabot secrets。
- **目前只支援 npm**：pnpm 或 yarn 之後需要的話再加上 input。
- **部署不在這裡處理**：preview 和 production 部署交給 Vercel 等平台的 git 整合；production 部署前的人工確認，在平台或 GitHub Environments 設定。
