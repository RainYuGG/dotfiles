#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

# ------------------------------------------------------------------------------
# 1. Detect Platform
# ------------------------------------------------------------------------------
echo "==> [1/8] Detecting platform..."
DETECTED_OS="$(uname -s)"
DETECTED_ARCH="$(uname -m)"

case "$DETECTED_OS" in
    Linux)  PLATFORM="ubuntu" ;;
    Darwin) PLATFORM="macos" ;;
    *)
        echo "Unsupported OS: $DETECTED_OS ($DETECTED_ARCH)" >&2
        exit 1
        ;;
esac

echo "Platform: $PLATFORM, Architecture: $DETECTED_ARCH"

ensure_homebrew() {
    if ! command -v brew >/dev/null 2>&1; then
        if [[ -x /opt/homebrew/bin/brew ]]; then
            eval "$(/opt/homebrew/bin/brew shellenv)"
        elif [[ -x /usr/local/bin/brew ]]; then
            eval "$(/usr/local/bin/brew shellenv)"
        else
            echo "Homebrew not found. Please install Homebrew from https://brew.sh and rerun this script." >&2
            exit 1
        fi
    fi
}

# Only the ANSI virtual keyboard should use this macOS preference.
apply_karabiner_modifiers() {
    local key=com.apple.keyboard.modifiermapping.1452-591-0 old xml
    local mapping='[{"HIDKeyboardModifierMappingDst":30064771300,"HIDKeyboardModifierMappingSrc":30064771129}]' # Caps Lock -> right Control
    if ! hidutil list --matching '{"VendorID":1452,"ProductID":591}' |
        awk '$1 ~ /^0x/ { if (!/Karabiner /) exit 1; found=1 } END { if (!found) exit 1 }'; then
        echo "Enable the ANSI virtual keyboard and disconnect devices sharing its IDs first." >&2
        return 1
    fi
    if old=$(defaults -currentHost read -g "$key" 2>/dev/null); then
        old=$(printf '%s' "$old" | plutil -convert json -o - -- - | jq -Sc 'map(map_values(tonumber))')
        [[ "$old" == "$mapping" ]] && return 0
        jq -n --arg key "$key" --argjson old "$old" '{($key): $old}' |
            plutil -convert xml1 -o "$1/macos-virtual-keyboard-$(date +%Y%m%d-%H%M%S)-$$.plist" -- -
    fi
    xml=$(printf '%s' "$mapping" | plutil -convert xml1 -o - -- -)
    defaults -currentHost write -g "$key" "$xml"
    launchctl kickstart -k "gui/$UID/org.pqrs.service.agent.Karabiner-Console-User-Server-v3" ||
        echo "Restart Karabiner-Elements to load the new modifier settings."
}

setup_karabiner() (
    local src="$REPO_ROOT/.config/karabiner/karabiner.json" dir="$HOME/.config/karabiner"
    local dst="$dir/karabiner.json" tmp
    brew list --cask karabiner-elements >/dev/null 2>&1 || brew install --cask karabiner-elements
    if [[ -f "$dst" || "${1:-}" == --with-modifiers ]]; then
        command -v jq >/dev/null || brew install jq
    fi
    umask 077
    mkdir -p "$dir/backups"
    [[ -L "$dst" ]] && dst=$(realpath "$dst")
    tmp=$(mktemp "$dir/.karabiner.XXXXXXXX")
    trap 'rm -f "$tmp"' EXIT
    if [[ ! -f "$dst" ]]; then
        cp "$src" "$tmp"
        mv "$tmp" "$dst"
    else
        # Merge only the managed rules into the selected profile, preserving rule priority.
        jq -e --slurpfile src "$src" '
            $src[0].profiles[0] as $base |
            if (.profiles | length) == 0 then .profiles = [$base] else
                (.profiles | map(.selected) | index(true) // 0) as $i |
                .profiles[$i].complex_modifications.rules |= (
                    (. // []) | map(select(
                        .description != "Dotfiles - Ctrl+A/C/V/W/T/L to Command" and
                        .description != "Dotfiles - Tap either Ctrl to switch ABC and Zhuyin" and
                        .description != "Dotfiles - Tap either Shift to switch ABC and Zhuyin"
                    )) |
                    reduce $base.complex_modifications.rules[] as $rule (.;
                        (map(.description) | index($rule.description) // length) as $j |
                        .[$j] = $rule)
                )
            end' "$dst" > "$tmp"
        if ! jq -es '.[0] == .[1]' "$dst" "$tmp" >/dev/null; then
            cp "$dst" "$dir/backups/karabiner-$(date +%Y%m%d-%H%M%S)-$$.json"
            mv "$tmp" "$dst"
        fi
    fi
    if [[ "${1:-}" == --with-modifiers ]]; then
        apply_karabiner_modifiers "$dir/backups"
    fi
    echo "Karabiner shortcuts installed. Open the app to finish any macOS permission prompts."
)

link_agent_path() {
    local src="$1" dst="$2"
    if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
        return 0
    fi
    # Only replace the old Codex link managed by this installer.
    if [[ -L "$dst" && "$dst" == "$HOME/.codex/AGENTS.md" && "$(readlink "$dst")" == "$REPO_ROOT/.codex/AGENTS.md" ]]; then
        ln -snf "$src" "$dst"
    elif [[ -e "$dst" || -L "$dst" ]]; then
        echo "Cannot link $dst to $src. Existing path left untouched." >&2
        return 1
    else
        ln -s "$src" "$dst"
    fi
}

setup_agents() {
    local shared="$HOME/.agents"
    mkdir -p "$HOME/.codex" "$HOME/.claude" "$HOME/.gemini/config"
    link_agent_path "$REPO_ROOT/.agents" "$shared"
    mkdir -p -m 700 "$REPO_ROOT/.agents/feedback"
    link_agent_path "$shared/AGENTS.md" "$HOME/.codex/AGENTS.md"
    link_agent_path "$shared/AGENTS.md" "$HOME/.claude/CLAUDE.md"
    link_agent_path "$shared/AGENTS.md" "$HOME/.gemini/config/AGENTS.md"
    # OMP reads ~/.agents/AGENTS.md. OMP, Codex and agy all scan ~/.agents/skills.
    link_agent_path "$shared/skills" "$HOME/.claude/skills"
    echo "Shared agent instructions and skills linked under $shared"
}

# Restore individual settings without running the rest of the installer.
if [[ $# -gt 0 ]]; then
    if [[ "$1" == "--agents" && $# -eq 1 ]]; then
        setup_agents
        exit 0
    fi
    if [[ "$1" != "--karabiner" || $# -gt 2 || ( $# -eq 2 && "$2" != "--with-modifiers" ) ]]; then
        echo "Usage: ./init.sh [--agents | --karabiner [--with-modifiers]]" >&2
        exit 2
    fi
    if [[ "$PLATFORM" != macos ]]; then
        echo "Karabiner-Elements requires macOS." >&2
        exit 1
    fi
    shift
    ensure_homebrew
    setup_karabiner "$@"
    exit 0
fi

# Sudo Privilege Escalation & Keep-alive (Ubuntu / Linux)
if [[ "$PLATFORM" == "ubuntu" ]]; then
    if [[ $EUID -ne 0 ]]; then
        echo "==> Validating sudo credentials upfront (prompted only once)..."
        sudo -v

        # Keep-alive: update existing sudo timestamp in background until script finishes
        while true; do
            sudo -n true
            sleep 60
            kill -0 "$$" || exit
        done 2>/dev/null &
        SUDO_KEEPALIVE_PID=$!
        trap 'kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true' EXIT
        echo "==> Sudo credentials verified and keep-alive active."
    fi
fi

# ------------------------------------------------------------------------------
# 2. Create Dotfiles Symlinks
# ------------------------------------------------------------------------------
echo "==> [2/8] Creating dotfiles symlinks..."
mkdir -p "$HOME/.config"
mkdir -p "$HOME/.config/git/hooks"
mkdir -p "$HOME/.config/opencode"
mkdir -p "$HOME/.config/herdr"
mkdir -p "$HOME/.config/herdr-app"
mkdir -p "$HOME/.config/herdr-app/themes"
mkdir -p "$HOME/.omp/agent"
mkdir -p "$HOME/.orca"
setup_agents
ln -snf "$REPO_ROOT/.tmux.conf" "$HOME/.tmux.conf"
ln -snf "$REPO_ROOT/.zshrc" "$HOME/.zshrc"
ln -snf "$REPO_ROOT/.config/nvim" "$HOME/.config/nvim"
ln -snf "$REPO_ROOT/.config/git/ignore" "$HOME/.config/git/ignore"
ln -snf "$REPO_ROOT/.config/git/hooks/pre-commit" "$HOME/.config/git/hooks/pre-commit"
chmod +x "$REPO_ROOT/.config/git/hooks/pre-commit" "$HOME/.config/git/hooks/pre-commit" 2>/dev/null || true
ln -snf "$REPO_ROOT/.config/opencode/opencode.jsonc" "$HOME/.config/opencode/opencode.jsonc"
ln -snf "$REPO_ROOT/.config/herdr/config.toml" "$HOME/.config/herdr/config.toml"
ln -snf "$REPO_ROOT/.config/herdr-app/keys.json" "$HOME/.config/herdr-app/keys.json"
ln -snf "$REPO_ROOT/.config/herdr-app/themes/gruvbox.json" "$HOME/.config/herdr-app/themes/gruvbox.json"
ln -snf "$REPO_ROOT/.config/omp/agent/models.yml" "$HOME/.omp/agent/models.yml"
ln -snf "$REPO_ROOT/.orca/keybindings.json" "$HOME/.orca/keybindings.json"

sync_codex_config() {
    local src="$1"
    local dst="$2"
    mkdir -p "$(dirname "$dst")"
    if [[ ! -f "$dst" ]]; then
        cp "$src" "$dst"
        chmod 600 "$dst"
        return 0
    fi
    if ! command -v python3 >/dev/null 2>&1 || ! python3 -c '' >/dev/null 2>&1; then
        echo "Error: working python3 is required to merge existing $dst" >&2
        return 1
    fi
    python3 - "$src" "$dst" <<'PY'
import os, re, sys, tempfile

src_path, dst_path = sys.argv[1], sys.argv[2]

def strip_toml_comment(line):
    in_quote = None
    escaped = False
    for idx, ch in enumerate(line):
        if escaped:
            escaped = False
            continue
        if in_quote == '"' and ch == "\\":
            escaped = True
            continue
        if ch in ('"', "'"):
            if in_quote is None:
                in_quote = ch
            elif in_quote == ch:
                in_quote = None
        elif ch == "#" and in_quote is None:
            return line[:idx]
    return line

def parse_section_key(line):
    code = strip_toml_comment(line).strip()
    if len(code) < 2 or not (code.startswith("[") and code.endswith("]")):
        return None
    if code.startswith("[[") and code.endswith("]]"):
        inner = code[2:-2].strip()
        prefix = "[["
    else:
        inner = code[1:-1].strip()
        prefix = "["
    parts = []
    buf = []
    in_quote = None
    escaped = False
    for ch in inner:
        if escaped:
            buf.append(ch)
            escaped = False
            continue
        if in_quote == '"' and ch == "\\":
            escaped = True
            continue
        if ch in ('"', "'"):
            if in_quote is None:
                in_quote = ch
            elif in_quote == ch:
                in_quote = None
            else:
                buf.append(ch)
        elif ch == "." and in_quote is None:
            parts.append("".join(buf).strip())
            buf = []
        else:
            buf.append(ch)
    parts.append("".join(buf).strip())
    return (prefix, tuple(parts))

def split_toml(text):
    preamble = []
    sections = []
    cur_key = None
    cur_lines = []
    for line in text.splitlines():
        sec_key = parse_section_key(line)
        if sec_key is not None:
            if cur_key is not None:
                sections.append((cur_key, cur_lines))
            cur_key = sec_key
            cur_lines = [line]
        elif cur_key is None:
            preamble.append(line)
        else:
            cur_lines.append(line)
    if cur_key is not None:
        sections.append((cur_key, cur_lines))
    return preamble, sections

def trim_trailing_blanks(lines):
    out = list(lines)
    while out and out[-1].strip() == "":
        out.pop()
    return out

with open(src_path, encoding="utf-8") as fh:
    src_pre, src_secs = split_toml(fh.read())
with open(dst_path, encoding="utf-8") as fh:
    dst_pre, dst_secs = split_toml(fh.read())

# Merge top-level key = value lines (deduplicating indented/repeated managed keys)
src_kv = {}
src_order = []
for line in trim_trailing_blanks(src_pre):
    m = re.match(r'^\s*([A-Za-z0-9_-]+)\s*=', line)
    if m:
        k = m.group(1)
        if k not in src_kv:
            src_order.append(k)
        src_kv[k] = line

seen_keys = set()
merged_pre = []
for dline in trim_trailing_blanks(dst_pre):
    dm = re.match(r'^\s*([A-Za-z0-9_-]+)\s*=', dline)
    if dm and dm.group(1) in src_kv:
        k = dm.group(1)
        if k not in seen_keys:
            merged_pre.append(src_kv[k])
            seen_keys.add(k)
    else:
        merged_pre.append(dline)
for k in src_order:
    if k not in seen_keys:
        merged_pre.append(src_kv[k])

# Replace managed sections in place (deduplicating repeated managed sections), preserving local sections
src_sec_map = {k: trim_trailing_blanks(ls) for k, ls in src_secs}
seen_secs = set()
merged_secs = []
for k, ls in dst_secs:
    if k in src_sec_map:
        if k not in seen_secs:
            merged_secs.append((k, src_sec_map[k]))
            seen_secs.add(k)
    else:
        merged_secs.append((k, trim_trailing_blanks(ls)))
for k, _ in src_secs:
    if k not in seen_secs:
        merged_secs.append((k, src_sec_map[k]))
        seen_secs.add(k)

blocks = []
if merged_pre:
    blocks.append("\n".join(merged_pre))
for _, ls in merged_secs:
    blocks.append("\n".join(ls))

out = "\n\n".join(blocks) + "\n"
dst_dir = os.path.dirname(os.path.abspath(dst_path))
tmp_path = None
try:
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=dst_dir, prefix=".config.toml.", delete=False) as tf:
        tmp_path = tf.name
        tf.write(out)
    os.chmod(tmp_path, 0o600)
    os.replace(tmp_path, dst_path)
    tmp_path = None
finally:
    if tmp_path and os.path.exists(tmp_path):
        os.unlink(tmp_path)
PY
}

sync_codex_config "$REPO_ROOT/.codex/config.toml" "$HOME/.codex/config.toml"
echo "Symlinks created (.tmux.conf, .zshrc, .config/nvim, .config/git, .config/opencode/opencode.jsonc, .config/herdr/config.toml, .config/herdr-app/keys.json, .config/herdr-app/themes/gruvbox.json, .omp/agent/models.yml, .orca/keybindings.json, .agents; synced .codex/config.toml)"

# ------------------------------------------------------------------------------
# 3. Install Base Packages via Package Manager (APT / Homebrew)
# ------------------------------------------------------------------------------
echo "==> [3/8] Installing base packages via package manager..."
if [[ "$PLATFORM" == "ubuntu" ]]; then
    echo "Installing Ubuntu base packages via apt..."
    sudo apt update
    sudo apt install -y \
        zsh tmux bat universal-ctags xclip unzip build-essential jq \
        ripgrep fd-find zoxide thefuck cmatrix tree gh ca-certificates curl gnupg

    # Ubuntu package names conflict resolution: fd-find installs as 'fdfind', bat as 'batcat'
    if command -v fdfind >/dev/null 2>&1 && ! command -v fd >/dev/null 2>&1; then
        echo "Creating symlink for fd (/usr/local/bin/fd -> $(which fdfind))..."
        sudo ln -sf "$(which fdfind)" /usr/local/bin/fd
    fi
    if command -v batcat >/dev/null 2>&1 && ! command -v bat >/dev/null 2>&1; then
        echo "Creating symlink for bat (/usr/local/bin/bat -> $(which batcat))..."
        sudo ln -sf "$(which batcat)" /usr/local/bin/bat
    fi
elif [[ "$PLATFORM" == "macos" ]]; then
    ensure_homebrew
    echo "Installing macOS packages via Homebrew..."
    brew install \
        tmux bat universal-ctags unzip ripgrep fd thefuck cmatrix tree gh \
        neovim helm kubernetes-cli go git-delta fzf zoxide node@22 tree-sitter-cli \
        gitleaks pre-commit jq

    setup_karabiner
fi

# ------------------------------------------------------------------------------
# 4. Set up Node.js and Snap Packages
# ------------------------------------------------------------------------------
echo "==> [4/8] Setting up Node.js and snap packages..."
if [[ "$PLATFORM" == "ubuntu" ]]; then
    if ! command -v node >/dev/null 2>&1 || [[ "$(node -v 2>/dev/null)" != v22* ]]; then
        echo "Ubuntu: Setting up NodeSource repository and installing Node.js 22..."
        sudo mkdir -p /etc/apt/keyrings /etc/apt/sources.list.d
        curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | sudo gpg --batch --yes --dearmor -o /etc/apt/keyrings/nodesource.gpg
        echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_22.x nodistro main" | sudo tee /etc/apt/sources.list.d/nodesource.list >/dev/null
        sudo apt update
        sudo apt install -y nodejs
    else
        echo "Ubuntu: Node.js 22 is already installed."
    fi

    echo "Ubuntu: Installing snap packages (nvim, helm, kubectl, go)..."
    for pkg in nvim helm kubectl go; do
        if ! snap list "$pkg" >/dev/null 2>&1; then
            echo "Installing $pkg via snap..."
            sudo snap install "$pkg" --classic
        else
            echo "$pkg is already installed via snap."
        fi
    done
else
    echo "macOS: Node.js and developer tools were already installed via Homebrew."
fi

mkdir -p "$HOME/.npm-global"
npm config set prefix "$HOME/.npm-global"
export PATH="$HOME/.npm-global/bin:$PATH"

if ! command -v bun >/dev/null 2>&1; then
    echo "Installing bun via npm..."
    npm install -g --allow-scripts=bun bun
else
    echo "bun is already installed."
fi
export PATH="$HOME/.bun/bin:$PATH"
export PATH="$HOME/.local/bin:$PATH"

if ! command -v opencode >/dev/null 2>&1; then
    echo "Installing opencode via npm..."
    npm install -g opencode-ai
else
    echo "opencode is already installed."
fi

if ! command -v omo >/dev/null 2>&1; then
    echo "Installing omo-ai via npm..."
    npm install -g omo-ai
else
    echo "omo is already installed."
fi

if ! command -v omp >/dev/null 2>&1; then
    echo "Installing oh-my-pi (omp)..."
    if command -v bun >/dev/null 2>&1; then
        bun install -g @oh-my-pi/pi-coding-agent
    else
        npm install -g @oh-my-pi/pi-coding-agent
    fi
else
    echo "omp is already installed."
fi

if ! command -v codex >/dev/null 2>&1; then
    echo "Installing OpenAI Codex CLI via npm..."
    npm install -g @openai/codex
else
    echo "codex is already installed."
fi

if ! command -v herdr >/dev/null 2>&1; then
    echo "Installing Herdr..."
    curl -fsSL https://herdr.dev/install.sh | sh
else
    echo "Herdr is already installed."
fi

HERDR_SPLITS_REF="v0.5.4"
if ! herdr plugin list | grep -F "[github:lmilojevicc/herdr-splits.nvim@$HERDR_SPLITS_REF]" >/dev/null; then
    herdr plugin install lmilojevicc/herdr-splits.nvim --ref "$HERDR_SPLITS_REF" --yes
else
    echo "Pinned Herdr splits navigation plugin is already installed."
fi

# ------------------------------------------------------------------------------
# 5. Install git-delta
# ------------------------------------------------------------------------------
echo "==> [5/8] Installing git-delta..."
if [[ "$PLATFORM" == "ubuntu" ]]; then
    if ! command -v delta >/dev/null 2>&1; then
        echo "Ubuntu: Downloading and installing .deb from dandavison/delta releases..."
        DELTA_ARCH="$(dpkg --print-architecture 2>/dev/null || uname -m)"
        case "$DELTA_ARCH" in
            amd64|x86_64) DELTA_ARCH="amd64" ;;
            arm64|aarch64) DELTA_ARCH="arm64" ;;
            *) echo "Unsupported architecture for delta: $DELTA_ARCH" >&2; exit 1 ;;
        esac
        DELTA_DEB="$(mktemp --suffix=.deb)"
        curl -fsSL "https://github.com/dandavison/delta/releases/download/0.18.2/git-delta_0.18.2_${DELTA_ARCH}.deb" -o "$DELTA_DEB"
        sudo dpkg -i "$DELTA_DEB"
        rm -f "$DELTA_DEB"
    else
        echo "git-delta is already installed."
    fi
else
    echo "macOS: git-delta is already installed via Homebrew."
fi

# Gitleaks for Ubuntu (macOS installed via Homebrew)
if [[ "$PLATFORM" == "ubuntu" ]]; then
    if ! command -v gitleaks >/dev/null 2>&1; then
        echo "Ubuntu: Downloading and installing gitleaks from GitHub releases..."
        GITLEAKS_ARCH="$(dpkg --print-architecture 2>/dev/null || uname -m)"
        case "$GITLEAKS_ARCH" in
            amd64|x86_64) GITLEAKS_ARCH="x64" ;;
            arm64|aarch64) GITLEAKS_ARCH="arm64" ;;
            *) echo "Unsupported architecture for gitleaks: $GITLEAKS_ARCH" >&2; exit 1 ;;
        esac
        GITLEAKS_VERSION="8.30.1"
        GITLEAKS_TAR="$(mktemp --suffix=.tar.gz)"
        curl -fsSL "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_${GITLEAKS_ARCH}.tar.gz" -o "$GITLEAKS_TAR"
        sudo tar -xzf "$GITLEAKS_TAR" -C /usr/local/bin gitleaks
        sudo chmod +x /usr/local/bin/gitleaks
        rm -f "$GITLEAKS_TAR"
    else
        echo "gitleaks is already installed."
    fi
fi

# ------------------------------------------------------------------------------
# 6. Install fzf
# ------------------------------------------------------------------------------
echo "==> [6/8] Installing fzf..."
if [[ "$PLATFORM" == "ubuntu" ]]; then
    if [[ ! -d "$HOME/.fzf" ]]; then
        echo "Ubuntu: Installing fzf via git clone..."
        git clone --depth 1 https://github.com/junegunn/fzf.git "$HOME/.fzf"
        "$HOME/.fzf/install" --all --no-update-rc
    else
        echo "Ubuntu: Updating existing fzf..."
        git -C "$HOME/.fzf" pull --ff-only || true
        "$HOME/.fzf/install" --all --no-update-rc
    fi
else
    echo "macOS: fzf is already installed via Homebrew."
fi

# ------------------------------------------------------------------------------
# 7. Shell and Terminal Extensions (oh-my-zsh, powerlevel10k, TPM)
# ------------------------------------------------------------------------------
echo "==> [7/8] Setting up oh-my-zsh, powerlevel10k, and TPM..."

# oh-my-zsh
if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
    echo "Cloning oh-my-zsh..."
    git clone https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
else
    echo "oh-my-zsh is already installed, checking for updates..."
    git -C "$HOME/.oh-my-zsh" pull --ff-only || true
fi

# powerlevel10k theme
P10K_DIR="$HOME/.oh-my-zsh/custom/themes/powerlevel10k"
if [[ ! -d "$P10K_DIR" ]]; then
    echo "Cloning powerlevel10k theme..."
    git clone https://github.com/romkatv/powerlevel10k.git "$P10K_DIR"
else
    echo "powerlevel10k is already installed, checking for updates..."
    git -C "$P10K_DIR" pull --ff-only || true
fi

# tpm (tmux plugin manager)
TPM_DIR="$HOME/.tmux/plugins/tpm"
if [[ ! -d "$TPM_DIR" ]]; then
    echo "Cloning tmux TPM..."
    git clone https://github.com/tmux-plugins/tpm.git "$TPM_DIR"
else
    echo "TPM is already installed, checking for updates..."
    git -C "$TPM_DIR" pull --ff-only || true
fi

echo "Installing/updating tmux plugins via TPM..."
"$TPM_DIR/bin/install_plugins" || true

# ------------------------------------------------------------------------------
# 8. Tool Configuration (Git, GitHub CLI, Kubectl, Neovim)
# ------------------------------------------------------------------------------
echo "==> [8/8] Configuring Git, GitHub CLI, Kubectl, and Neovim..."

# Git config
git config --global core.editor nvim
git config --global core.excludesfile "$HOME/.config/git/ignore"
git config --global core.hooksPath "$HOME/.config/git/hooks"
git config --global merge.conflictstyle diff3
git config --global diff.colorMoved default
git config --global filter.clean-secrets.clean "sed -E -e 's/^(export LOCAL_SERVER_API_KEY=\")[^\"]*(\")/\1\2/' -e 's/^(export CODEX_SUB2API_API_KEY=\")[^\"]*(\")/\1\2/'"
git config --global filter.clean-secrets.smudge "cat"
if command -v delta >/dev/null 2>&1; then
    git config --global core.pager delta
    git config --global interactive.diffFilter 'delta --color-only'
    git config --global delta.navigate true
    git config --global delta.dark true
    git config --global delta.side-by-side true
fi

# GitHub CLI
if command -v gh >/dev/null 2>&1; then
    gh config set editor nvim
    gh config set git_protocol ssh
    if ! gh auth status >/dev/null 2>&1; then
        echo "Tip: Run 'gh auth login' to authenticate with GitHub CLI."
    fi
fi

# Kubectl zsh completion
if command -v kubectl >/dev/null 2>&1; then
    kubectl completion zsh > "$HOME/.kube-completion.bash"
fi

# Oh My Pi (omp) zsh completion
if command -v omp >/dev/null 2>&1; then
    omp completions zsh > "$HOME/.omp-completion.zsh" 2>/dev/null || true
fi

# OpenAI Codex CLI zsh completion
if command -v codex >/dev/null 2>&1; then
    codex completion zsh > "$HOME/.codex-completion.zsh" 2>/dev/null || true
fi

# Neovim plugins update
if command -v nvim >/dev/null 2>&1; then
    echo "Updating Neovim plugins via Lazy..."
    nvim --headless "+Lazy! update" +qa || true
fi

set_zshrc_env_key() {
    local zshrc_path="$1"
    local var_name="$2"
    local value="$3"
    if ! command -v python3 >/dev/null 2>&1 || ! python3 -c '' >/dev/null 2>&1; then
        echo "Error: working python3 is required to update $zshrc_path" >&2
        return 1
    fi
    printf '%s' "$value" | python3 -c '
import os, stat, sys, tempfile

path, var = sys.argv[1], sys.argv[2]
val = sys.stdin.read()
if any(c in val for c in ("\"", "\n", "\r")):
    sys.stderr.write(f"Error: {var} cannot contain double quotes or newlines.\n")
    sys.exit(1)

escaped = val.replace("\\", "\\\\").replace("$", "\\$").replace("`", "\\`")
target = f"export {var}=\"\""
replacement = f"export {var}=\"{escaped}\""

with open(path, encoding="utf-8") as fh:
    lines = fh.readlines()

replaced = False
out = []
for line in lines:
    if not replaced and line.rstrip("\n") == target:
        out.append(replacement + "\n")
        replaced = True
    else:
        out.append(line)
if not replaced:
    sys.stderr.write(f"Error: placeholder {target!r} not found in {path}.\n")
    sys.exit(1)

mode = stat.S_IMODE(os.stat(path).st_mode)
dst_dir = os.path.dirname(os.path.abspath(path))
tmp_path = None
try:
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=dst_dir, prefix=".zshrc.", delete=False) as tf:
        tmp_path = tf.name
        tf.writelines(out)
    os.chmod(tmp_path, mode)
    os.replace(tmp_path, path)
    tmp_path = None
finally:
    if tmp_path and os.path.exists(tmp_path):
        os.unlink(tmp_path)
' "$zshrc_path" "$var_name"
}

# Local API Keys setup (stored locally in .zshrc, sanitized upon Git commit via clean-filter)
if grep -Fxq 'export LOCAL_SERVER_API_KEY=""' "$REPO_ROOT/.zshrc" 2>/dev/null; then
    if [[ -t 0 ]]; then
        read -rsp "Enter Local Server API Key (saved into local .zshrc, automatically sanitized on commit): " INPUT_KEY
        echo ""
        if [[ -n "$INPUT_KEY" ]]; then
            if set_zshrc_env_key "$REPO_ROOT/.zshrc" "LOCAL_SERVER_API_KEY" "$INPUT_KEY"; then
                echo "Local Server API Key configured in .zshrc."
            fi
        fi
    fi
fi

if grep -Fxq 'export CODEX_SUB2API_API_KEY=""' "$REPO_ROOT/.zshrc" 2>/dev/null; then
    if [[ -t 0 ]]; then
        read -rsp "Enter Codex sub2api API Key (saved into local .zshrc, automatically sanitized on commit): " INPUT_CODEX_KEY
        echo ""
        if [[ -n "$INPUT_CODEX_KEY" ]]; then
            if set_zshrc_env_key "$REPO_ROOT/.zshrc" "CODEX_SUB2API_API_KEY" "$INPUT_CODEX_KEY"; then
                echo "Codex sub2api API Key configured in .zshrc."
            fi
        fi
    fi
fi

echo "==> All setup steps completed successfully!"
