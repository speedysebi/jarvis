#!/usr/bin/env bash
# setup.sh - set up OpenJarvis on Ubuntu with an AMD Radeon AI PRO R9700 (RDNA4, gfx1201, 32 GB).
#
# Usage:
#   ./setup.sh            # run every phase in order (same as: ./setup.sh all)
#   ./setup.sh <phase>    # run one phase: preflight | gpu | ollama | openjarvis | model | swift | gui | verify
#
# Environment overrides:
#   OPENJARVIS_REPO_URL   OpenJarvis git repo to install (default: upstream). Set to your fork if you have one.
#   JARVIS_MODEL          Main model to pull and make default (default: qwen3.5:27b, ~17 GB, fits in 32 GB VRAM)
#   WITH_GUI=1            Also run the gui phase (installs Node.js 22 for `jarvis gui`)
#   WITH_SWIFT=1          Pull Swift Qwen4 as the default instead of qwen3.5:27b
#   SWIFT_MODEL           HF GGUF Ollama model (default: IQ3_XXS, ~56.5 GB disk)
#
# Safe to re-run: every phase checks what is already done.

set -euo pipefail

OPENJARVIS_REPO_URL="${OPENJARVIS_REPO_URL:-https://github.com/open-jarvis/OpenJarvis.git}"
JARVIS_MODEL_EXPLICIT="${JARVIS_MODEL:-}"
JARVIS_MODEL="${JARVIS_MODEL:-qwen3.5:27b}"
SWIFT_MODEL="${SWIFT_MODEL:-hf.co/ukisai/Swift-Qwen4-35B-A3B-GSQ-RCO-GGUF:IQ3_XXS}"
if [[ "${WITH_SWIFT:-0}" == "1" && -z "$JARVIS_MODEL_EXPLICIT" ]]; then JARVIS_MODEL="$SWIFT_MODEL"; fi
OPENJARVIS_HOME="${OPENJARVIS_HOME:-$HOME/.openjarvis}"
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"

info() { printf '\033[36m[info]\033[0m %s\n' "$*"; }
ok()   { printf '\033[32m[ok]\033[0m   %s\n' "$*"; }
warn() { printf '\033[33m[warn]\033[0m %s\n' "$*"; }
fail() { printf '\033[31m[fail]\033[0m %s\n' "$*" >&2; exit 1; }

need_sudo() {
    if [[ $EUID -eq 0 ]]; then fail "Run this as your normal user, not root. It calls sudo where needed."; fi
    sudo -v || fail "sudo is required for system packages."
}

# ---------------------------------------------------------------------------
phase_preflight() {
    info "Preflight checks"
    [[ -r /etc/os-release ]] && . /etc/os-release
    if [[ "${ID:-}" != "ubuntu" ]]; then
        warn "This was written for Ubuntu; detected '${ID:-unknown}'. Continuing anyway."
    else
        ok "Ubuntu ${VERSION_ID:-?}"
    fi

    [[ "$(uname -m)" == "x86_64" ]] || fail "Expected x86_64, got $(uname -m)."

    local kver major minor
    kver="$(uname -r)"; major="${kver%%.*}"; minor="$(echo "$kver" | cut -d. -f2)"
    if (( major < 6 || (major == 6 && minor < 14) )); then
        warn "Kernel $kver is older than 6.14. RDNA4 (R9700) needs a recent amdgpu driver."
        warn "On Ubuntu 24.04 install the HWE kernel, then reboot:"
        warn "    sudo apt install -y linux-generic-hwe-24.04 && sudo reboot"
    else
        ok "Kernel $kver"
    fi

    if lspci -nn 2>/dev/null | grep -Ei 'vga|display|3d' | grep -qi 'AMD\|ATI'; then
        ok "AMD GPU: $(lspci 2>/dev/null | grep -Ei 'vga|display|3d' | grep -i 'AMD\|ATI' | head -1 | cut -d: -f3- | xargs)"
    else
        warn "No AMD GPU found by lspci. Check the card is seated and powered."
    fi

    local free_gb
    free_gb="$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')"
    if (( free_gb < 40 )); then
        warn "Only ${free_gb} GB free in \$HOME. Plan on ~40 GB (OpenJarvis + models)."
    else
        ok "${free_gb} GB free"
    fi
}

# ---------------------------------------------------------------------------
phase_gpu() {
    info "GPU access (amdgpu kernel driver + permissions)"
    need_sudo
    sudo apt-get update -q
    sudo apt-get install -y git curl build-essential pkg-config pciutils

    if ! lsmod | grep -q '^amdgpu'; then
        warn "amdgpu kernel module is not loaded. Install a newer kernel (see preflight) and reboot."
    else
        ok "amdgpu module loaded"
    fi

    if [[ -e /dev/kfd ]]; then
        ok "/dev/kfd present (ROCm compute interface)"
    else
        warn "/dev/kfd missing - GPU compute won't work until the amdgpu driver is loaded."
    fi

    local changed=0
    for g in render video; do
        if ! id -nG "$USER" | tr ' ' '\n' | grep -qx "$g"; then
            sudo usermod -aG "$g" "$USER"; changed=1
        fi
    done
    if (( changed )); then
        warn "Added $USER to render/video groups. Log out and back in (or reboot) before using the GPU."
    else
        ok "$USER is in render and video groups"
    fi
    # Note: a full ROCm install is NOT required. Ollama's Linux installer ships its own
    # ROCm runtime libraries; it only needs the kernel driver above.
}

# ---------------------------------------------------------------------------
phase_ollama() {
    info "Ollama (local model server, AMD ROCm build)"
    if command -v ollama >/dev/null 2>&1; then
        ok "ollama already installed ($(ollama --version 2>/dev/null | head -1))"
    else
        need_sudo
        # Official installer: detects the AMD GPU and adds the ROCm runtime bundle,
        # creates the 'ollama' systemd service.
        curl -fsSL https://ollama.com/install.sh | sh
    fi

    if command -v systemctl >/dev/null 2>&1 && systemctl list-unit-files ollama.service >/dev/null 2>&1; then
        sudo systemctl enable --now ollama >/dev/null 2>&1 || true
    fi

    for _ in $(seq 1 30); do
        if curl -fsS http://localhost:11434/api/tags >/dev/null 2>&1; then ok "ollama is responding on :11434"; return 0; fi
        sleep 1
    done
    fail "ollama did not respond on http://localhost:11434 within 30s. Check: journalctl -u ollama -n 50"
}

# ---------------------------------------------------------------------------
phase_openjarvis() {
    info "OpenJarvis (official installer, from $OPENJARVIS_REPO_URL)"
    # The official installer: installs uv, clones the repo into ~/.openjarvis/src, creates the venv,
    # writes ~/.openjarvis/config.toml, pulls the small qwen3.5:2b starter model, puts `jarvis` in
    # ~/.local/bin, and starts a background job that installs Rust and builds the native extension.
    # --no-analytics: don't send install telemetry.
    curl -fsSL https://open-jarvis.github.io/OpenJarvis/install.sh \
        | OPENJARVIS_REPO_URL="$OPENJARVIS_REPO_URL" OPENJARVIS_HOME="$OPENJARVIS_HOME" bash -s -- --no-analytics

    command -v jarvis >/dev/null 2>&1 || fail "'jarvis' not on PATH. Open a new terminal (or: source ~/.bashrc) and re-run."
    ok "jarvis installed at $(command -v jarvis)"
    info "Rust + native extension keep building in the background. Progress: jarvis doctor"
    info "Log: $OPENJARVIS_HOME/.state/bg-orchestrator.log"
}

# ---------------------------------------------------------------------------
phase_model() {
    info "Pulling $JARVIS_MODEL and making it the default"
    ollama pull "$JARVIS_MODEL"

    local py="$OPENJARVIS_HOME/.venv/bin/python"
    [[ -x "$py" ]] || fail "OpenJarvis venv not found at $OPENJARVIS_HOME/.venv - run the openjarvis phase first."

    # Edit config.toml in place (keeps everything the installer wrote; backup first).
    "$py" - "$JARVIS_MODEL" <<'PYEOF'
import os, shutil, sys
from pathlib import Path
import tomlkit
from openjarvis.core.config import DEFAULT_CONFIG_PATH

path = Path(os.environ.get("OPENJARVIS_CONFIG") or DEFAULT_CONFIG_PATH).expanduser().resolve()
doc = tomlkit.parse(path.read_text(encoding="utf-8")) if path.exists() else tomlkit.document()
if path.exists():
    shutil.copy2(path, path.with_suffix(".toml.bak"))
for section in ("engine", "intelligence"):
    if section not in doc:
        doc.add(section, tomlkit.table())
doc["engine"]["default"] = "ollama"
doc["intelligence"]["default_model"] = sys.argv[1]
doc["intelligence"]["preferred_engine"] = "ollama"
path.write_text(tomlkit.dumps(doc), encoding="utf-8")
print(f"updated {path} (backup: {path.with_suffix('.toml.bak')})")
PYEOF
    ok "Default model: $JARVIS_MODEL"
}

# ---------------------------------------------------------------------------
phase_swift() {
    info "Swift Qwen4-35B-A3B (UkisAI GSQ-RCO GGUF)"
    # The published BF16 repository is ~114 GB. The two-shard IQ3_XXS GGUF
    # uses ~56.5 GB on disk and ~14 GB of weights on the GPU; the n-gram shard
    # is memory-mapped from SSD. Keep this opt-in because of download size.
    local free_gb
    free_gb="$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')"
    if ! ollama list 2>/dev/null | awk 'NR>1{print $1}' | grep -Fqx "$SWIFT_MODEL"; then
        (( free_gb >= 60 )) || fail "Swift needs about 57 GB free for its GGUF shards (plus room for cache); only ${free_gb} GB available."
    fi
    JARVIS_MODEL="$SWIFT_MODEL" phase_model
    info "Check GPU offload with: ollama run '$SWIFT_MODEL' 'Say hello'; ollama ps"
    info "If Ollama cannot load the split GGUF, use the llama.cpp route in USAGE.md."
}

# ---------------------------------------------------------------------------
phase_gui() {
    info "Node.js 22 for 'jarvis gui'"
    local nodever=0
    command -v node >/dev/null 2>&1 && nodever="$(node -v | tr -d v | cut -d. -f1)"
    if (( nodever >= 22 )); then
        ok "node $(node -v)"
        return 0
    fi
    need_sudo
    curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
    sudo apt-get install -y nodejs
    ok "node $(node -v)"
}

# ---------------------------------------------------------------------------
phase_verify() {
    info "Verifying"
    local rc=0

    # A separate `./setup.sh verify` should check the model selected by the
    # previous model/swift phase, unless the caller explicitly requested one.
    if [[ -z "$JARVIS_MODEL_EXPLICIT" && -x "$OPENJARVIS_HOME/.venv/bin/python" ]]; then
        local configured_model
        configured_model="$("$OPENJARVIS_HOME/.venv/bin/python" - "$OPENJARVIS_HOME/config.toml" <<'PYEOF'
import pathlib, sys, tomllib
p = pathlib.Path(sys.argv[1])
print(tomllib.loads(p.read_text()).get('intelligence', {}).get('default_model', '') if p.exists() else '')
PYEOF
)"
        [[ -z "$configured_model" ]] || JARVIS_MODEL="$configured_model"
    fi

    command -v jarvis >/dev/null 2>&1 && ok "jarvis on PATH" || { warn "jarvis not on PATH (open a new terminal)"; rc=1; }
    curl -fsS http://localhost:11434/api/tags >/dev/null 2>&1 && ok "ollama up" || { warn "ollama not responding"; rc=1; }
    ollama list 2>/dev/null | awk 'NR>1{print $1}' | grep -qx "$JARVIS_MODEL" \
        && ok "model $JARVIS_MODEL present" || { warn "model $JARVIS_MODEL not pulled"; rc=1; }

    info "GPU offload check: loading $JARVIS_MODEL with a one-word prompt..."
    if ollama run "$JARVIS_MODEL" "Reply with just: ok" >/dev/null 2>&1; then
        local proc
        proc="$(ollama ps 2>/dev/null | awk 'NR>1' | grep -F "$JARVIS_MODEL" || true)"
        echo "    $proc"
        if grep -q 'GPU' <<<"$proc" && [[ "$JARVIS_MODEL" == *Swift-Qwen4* ]]; then
            ok "Swift model uses the GPU (its n-gram table may remain on SSD/CPU)"
        elif grep -q 'GPU' <<<"$proc" && ! grep -q 'CPU' <<<"$proc"; then
            ok "model is running on the GPU"
        else
            warn "model is NOT fully on the GPU. See AGENTS.md -> Troubleshooting -> 'Model runs on CPU'."
            rc=1
        fi
    else
        warn "ollama run failed"; rc=1
    fi

    info "jarvis doctor:"
    jarvis doctor || rc=1

    info "End-to-end test (jarvis ask):"
    if jarvis ask "Say hello in five words." ; then ok "jarvis answered"; else warn "jarvis ask failed"; rc=1; fi

    (( rc == 0 )) && ok "All checks passed." || warn "Some checks failed - see above and AGENTS.md -> Troubleshooting."
    return $rc
}

# ---------------------------------------------------------------------------
main() {
    local phase="${1:-all}"
    case "$phase" in
        all)
            phase_preflight
            phase_gpu
            phase_ollama
            phase_openjarvis
            if [[ "${WITH_SWIFT:-0}" == "1" ]]; then phase_swift; else phase_model; fi
            [[ "${WITH_GUI:-0}" == "1" ]] && phase_gui
            phase_verify
            ;;
        preflight|gpu|ollama|openjarvis|model|swift|gui|verify) "phase_$phase" ;;
        -h|--help|help) sed -n '2,14p' "$0" ;;
        *) fail "Unknown phase '$phase'. Use: all | preflight | gpu | ollama | openjarvis | model | swift | gui | verify" ;;
    esac
}

main "$@"
