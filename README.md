# dotfiles

跨平台終端開發環境自動化設定（支援 **Ubuntu 22.04+** 與 **macOS**），透過單一腳本 [`init.sh`](init.sh) 一鍵完成套件安裝、設定檔部署與機密防護。

## 主要功能

- **Shell 與終端工具**：Zsh + Oh My Zsh + Powerlevel10k，整合 `fzf`、`zoxide`、`ripgrep`、`fd`、`bat`，自動處理 Ubuntu／macOS 指令差異。
- **多工與視窗管理**：Tmux（TPM）、Herdr 與 Orca IDE，提供一致的 Pane 分割與跨 Neovim 導航操作。
- **編輯器（Neovim）**：Lazy.nvim 管理外掛，內建 Mason + LSP、自動補全、程式碼格式化、診斷面板、摺疊（`nvim-ufo`）與檔案樹。
- **AI Coding Agents**：自動化安裝與配置 **OpenCode**、**Oh My Pi (`omp`)** 與 **OpenAI Codex CLI (`codex`)**，集中管理模型設定、Zsh 自動補全與全域指令（含 CodeGraph MCP）。
- **Git 與 Kubernetes**：整合 Git Delta 差異檢視、GitHub CLI (`gh`)、`kubectl` 自動補全，以及基於 `fzf` 的分支切換（`gco`）與 Pod 互動操作（`kgp` / `kpod` / `kcp`）。
- **機密防外洩機制**：
  - **Git Clean Filter 自動脫敏**：本機於 `.zshrc` 填寫的 API Key（`LOCAL_SERVER_API_KEY`、`CODEX_SUB2API_API_KEY`）在 commit 時自動清空，不進入版本庫。
  - **全域 Pre-Commit + Gitleaks**：透過全域 Git Hook 與 Gitleaks 掃描暫存區，攔截未脫敏的金鑰與高熵憑證。

## 快速開始

**系統需求**：Ubuntu 22.04+（需 `sudo`）或 macOS（需預先安裝 [Homebrew](https://brew.sh)）。

```bash
git clone https://github.com/RainYuGG/dotfiles.git ~/dotfiles
cd ~/dotfiles
./init.sh
exec zsh
```

## macOS 快捷鍵

執行 `./init.sh --karabiner` 可單獨安裝 Karabiner-Elements 並套用 [karabiner.json](.config/karabiner/karabiner.json)。新環境直接複製設定檔，已有設定時用 `jq` 合併到使用中的設定檔，修改前備份到 `~/.config/karabiner/backups/`。完整執行 `./init.sh` 也包含這一步。

- 一般 App 中，左右 `Ctrl` 搭配 `A / C / V / W / T / L / R / F` 會送出對應的 `⌘` 快捷鍵。終端機、Orca、Herdr 和 VS Code（含 Insiders）保留原本的 `Ctrl` 操作。
- 在注音模式輕點左或右 `Ctrl` 會切到 ABC。在 ABC 輕點則送出 macOS 的 `Ctrl+空白` 回到上一個輸入來源，避免直接指定注音時選單已切換卻仍打出英文。若上一個是韓文，先從選單選一次注音，再輕點 `Ctrl` 切到 ABC。
- 輕點需在 250 毫秒內單獨放開，適用於所有 App。長按、組合鍵及韓文模式下的 `Ctrl` 維持原樣。套用時會移除舊的輕點 `Shift` 切換規則。
- 第一次使用時依照提示啟用背景服務和驅動程式，授權 **Karabiner-Core-Service** 使用「Device Control and Data Access」與「Input Monitoring」。

若 macOS 在 ANSI 虛擬鍵盤上交換了 `⌘` 和 `Option`，啟用 Karabiner 後可執行 `./init.sh --karabiner --with-modifiers`。此選項備份並重設虛擬鍵盤的修飾鍵，只保留 `Caps Lock → 右 Ctrl`。恢復 `Ctrl` 後可能會觸發原本的 `Ctrl+空白` 輸入法快捷鍵。

## 設定 API Key（Secrets）

執行 `./init.sh` 時若尚未設定金鑰，會互動提示輸入並寫入本機 `.zshrc`；也可隨時手動編輯 `~/.zshrc`：

```bash
export LOCAL_SERVER_API_KEY="<your-local-server-key>"
export CODEX_SUB2API_API_KEY="<your-codex-sub2api-key>"
```

修改後執行 `so`（或 `exec zsh`）生效。金鑰透過 Git `clean-secrets` Filter 在 commit 時自動清空為 `""`，並由全域 Pre-Commit Hook 與 Gitleaks 攔截，不會進入版本庫。

## 目錄結構

```text
dotfiles/
├── .codex/              # Codex CLI 全域指令與核心設定範本
├── .config/
│   ├── git/             # 全域 Git 忽略規則與 Pre-Commit (Gitleaks) Hook
│   ├── herdr/           # Herdr 終端多工器設定
│   ├── herdr-app/       # Herdr App 快捷鍵與 Gruvbox 主題
│   ├── karabiner/       # macOS 快捷鍵與 Ctrl 中英切換
│   ├── nvim/            # Neovim (Lazy.nvim, LSP, 補全, 摺疊)
│   ├── omp/             # Oh My Pi 本地模型設定
│   └── opencode/        # OpenCode 設定
├── .orca/               # Orca IDE 跨平台快捷鍵
├── .tmux.conf           # Tmux 設定
├── .zshrc               # Zsh 設定、別名與自動脫敏環境變數
├── .gitattributes       # 綁定 clean-secrets 過濾器
└── init.sh              # 跨平台一鍵安裝與同步腳本
```
