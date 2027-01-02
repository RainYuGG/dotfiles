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

在 repo 根目錄執行下列指令，即可單獨安裝 Karabiner-Elements 並套用快捷鍵。

```bash
./init.sh --karabiner
```

完整執行 `./init.sh` 時也會套用相同規則。新環境會使用 [Karabiner 備份](.config/karabiner/backup/karabiner.json)（ANSI 鍵盤）。已有設定時，只在使用中的設定檔新增或更新這兩條規則。修改前會將原檔存到 `~/.config/karabiner/backups/`。

- **輕點左或右 `Shift`** 可在 ABC 與注音間切換，適用於所有 App。請先在 macOS 加入這兩種輸入來源。單獨按下並在 250 毫秒內放開才會切換。長按、組合鍵、韓文輸入及 `Ctrl+空白` 維持原有操作。
- 在一般 App 中，左右 `Ctrl` 搭配 `A / C / V / W / T / L / R` 會送出相同的 `⌘` 快捷鍵。原本的 `⌘` 快捷鍵仍可使用。
- Terminal、iTerm2 等終端機、Orca、Herdr 和 VS Code（含 Insiders）保留原本的 `Ctrl` 操作，例如 tmux 的 `Ctrl+A` 和中斷程式的 `Ctrl+C`。排除設定適用於整個 App。
- 首次開啟 Karabiner-Elements 時，請依提示啟用背景服務和鍵盤驅動程式，並在「隱私權與安全性」授權 **Karabiner-Core-Service** 使用「Device Control and Data Access」與「Input Monitoring」。

### 選用：還原這台 Mac 的修飾鍵

在 Chrome 按 `Ctrl+L` 應會選取網址列。若 macOS 又把虛擬鍵盤的 `⌘` 換成 `Option`，請先確認 Karabiner 已啟用，再執行下列指令。

```bash
./init.sh --karabiner --with-modifiers
```

這會另外套用 [ANSI 虛擬鍵盤對照表](.config/karabiner/backup/macos-virtual-keyboard.plist)，保留 `Caps Lock → 右 Ctrl`，讓 `Ctrl`、`⌘`、`Option` 各自送出原按鍵。若對照表有變，會先備份原有對照並重新連接虛擬鍵盤。輸入法快捷鍵設定維持原值，但恢復 `Ctrl` 後可能會觸發 macOS 原本的 `Ctrl+空白`。一般安裝不會改動修飾鍵。[調整前的對照表](.config/karabiner/backup/macos-virtual-keyboard-before.plist)僅供比對。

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
│   ├── karabiner/       # macOS 快捷鍵、Shift 切換中英及修飾鍵備份
│   ├── nvim/            # Neovim (Lazy.nvim, LSP, 補全, 摺疊)
│   ├── omp/             # Oh My Pi 本地模型設定
│   └── opencode/        # OpenCode 設定
├── .orca/               # Orca IDE 跨平台快捷鍵
├── .tmux.conf           # Tmux 設定
├── .zshrc               # Zsh 設定、別名與自動脫敏環境變數
├── .gitattributes       # 綁定 clean-secrets 過濾器
└── init.sh              # 跨平台一鍵安裝與同步腳本
```
