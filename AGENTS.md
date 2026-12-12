# Agent runbook: set up OpenJarvis on this Ubuntu PC

You are an AI coding agent running on the user's Ubuntu machine. Your job is to install
[OpenJarvis](https://github.com/open-jarvis/OpenJarvis) (a local-first personal AI assistant from
Stanford) so it runs on this PC's **AMD Radeon AI PRO R9700** GPU, then show the user it works.

## Target machine

- Ubuntu (22.04 / 24.04 / newer), x86_64
- GPU: AMD Radeon AI PRO R9700 — RDNA4, LLVM target `gfx1201`, **32 GB VRAM**
- Inference engine: **Ollama** with its bundled ROCm runtime (no separate full ROCm install needed)
- Main model: `qwen3.5:27b` (~17 GB, fits fully in VRAM). Starter model `qwen3.5:2b` is pulled too.
- Optional Swift model: `hf.co/ukisai/Swift-Qwen4-35B-A3B-GSQ-RCO-GGUF:IQ3_XXS`.
  Its ~56.5 GB download needs a fast SSD and at least 60 GB free. See `USAGE.md`.

## Ground rules

- Run as the normal user, never as root. `setup.sh` calls `sudo` itself; the user may need to type
  their password. If you can't answer a sudo prompt, ask the user to run that phase themselves.
- Don't send install analytics (the script passes `--no-analytics`).
- Don't expose the OpenJarvis server beyond `127.0.0.1` unless the user asks.
- Before any reboot or logout, **stop and tell the user** — don't reboot on your own.
- Report honestly: if a check fails, show the output and what you tried.

## Steps

Run from the root of this repo. Each phase is safe to re-run.

```bash
chmod +x setup.sh
./setup.sh preflight     # OS, kernel, GPU, disk. Read the warnings.
```

**If preflight warns the kernel is older than 6.14**: RDNA4 needs a newer amdgpu driver. On 24.04:
`sudo apt install -y linux-generic-hwe-24.04`, then ask the user to reboot, then continue.

```bash
./setup.sh gpu           # build tools, checks amdgpu + /dev/kfd, adds user to render/video groups
```

**If `gpu` says it added the user to groups**: the user must log out and back in (or reboot)
before GPU access works. Ask them to, then resume with the next phase.

```bash
./setup.sh ollama        # installs Ollama (AMD build), starts the systemd service
./setup.sh openjarvis    # runs the official OpenJarvis installer
./setup.sh model         # pulls qwen3.5:27b, sets it as default in ~/.openjarvis/config.toml
WITH_GUI=1 ./setup.sh gui   # optional: Node.js 22 for `jarvis gui`
./setup.sh verify        # GPU offload check, jarvis doctor, end-to-end test
```

If the user requests the linked Swift Qwen4 model, run `./setup.sh swift` after the Ollama and
OpenJarvis phases, then `./setup.sh verify`. For a new machine, `WITH_SWIFT=1 ./setup.sh` selects
it during the full install. Don't download the 114 GB original BF16 files onto a single R9700.
The GGUF has two shards: model weights on GPU and a large n-gram table mapped from SSD. If Ollama
can't import or run it, follow the llama.cpp fallback in `USAGE.md` and report the actual error.

Or all at once: `./setup.sh` (add `WITH_GUI=1` for the GUI).

### Options

- To install from the user's own **fork** of OpenJarvis instead of upstream:
  `OPENJARVIS_REPO_URL=https://github.com/<user>/OpenJarvis.git ./setup.sh openjarvis`
- Different model: `JARVIS_MODEL=qwen3.5:9b ./setup.sh model` (faster, less capable).
- Swift tier: `SWIFT_MODEL=hf.co/ukisai/Swift-Qwen4-35B-A3B-GSQ-RCO-GGUF:IQ3_S ./setup.sh swift`
  (~57.6 GB disk, higher quality and slightly more VRAM use).

## Done means

`./setup.sh verify` ends with **All checks passed**, in particular:

1. `ollama ps` shows the model at `100% GPU`.
   For Swift, a CPU/GPU split may be normal because its n-gram table is memory-mapped from SSD;
   confirm the model weights are GPU offloaded and responses work.
2. `jarvis doctor` reports no errors. (The Rust native extension builds in the background after
   install and can take 5–15 minutes; re-run `jarvis doctor` until it's done. Log:
   `~/.openjarvis/.state/bg-orchestrator.log`.)
3. `jarvis ask "Say hello in five words."` returns an answer.

Then tell the user how to use it — point them to `USAGE.md`.

## Where things are

| What | Where |
|---|---|
| OpenJarvis source + venv | `~/.openjarvis/src`, `~/.openjarvis/.venv` |
| Config | `~/.openjarvis/config.toml` (backup made by `setup.sh model`: `config.toml.bak`) |
| `jarvis` command | `~/.local/bin/jarvis` |
| Install state / logs | `~/.openjarvis/.state/` |
| Ollama service logs | `journalctl -u ollama` |
| Uninstall OpenJarvis | `jarvis-uninstall` |

## Troubleshooting

**`jarvis: command not found`** — `source ~/.bashrc` or open a new terminal (`~/.local/bin` was
added to PATH).

**Model runs on CPU (`ollama ps` shows CPU)**
1. Check Ollama saw the GPU: `journalctl -u ollama -b | grep -iE 'gfx|rocm|amdgpu|gpu'`.
   You want a line mentioning `gfx1201`.
2. Confirm `/dev/kfd` exists and `ls -l /dev/kfd /dev/dri/renderD*` is group `render`.
   The `ollama` service user must be in `render` and `video`:
   `sudo usermod -aG render,video ollama && sudo systemctl restart ollama`.
3. Old Ollama: `curl -fsSL https://ollama.com/install.sh | sh` to update (RDNA4 support is in
   recent releases), then `sudo systemctl restart ollama`.
4. Old kernel: see the kernel note above.
5. Last resort, force the target: `sudo systemctl edit ollama`, add
   ```
   [Service]
   Environment="HSA_OVERRIDE_GFX_VERSION=12.0.1"
   ```
   then `sudo systemctl daemon-reload && sudo systemctl restart ollama`.
6. If Ollama still won't use the GPU, install full ROCm from AMD's official docs
   (rocm.docs.amd.com → Install → Ubuntu, use the current `amdgpu-install` package and
   `--usecase=rocm`), reboot, and check `rocminfo | grep gfx1201`.

**Model only partly on GPU** — another program is using VRAM, or the context is large. Close it,
or use a smaller model (`qwen3.5:9b`).

**`jarvis doctor` says the Rust extension is missing** — wait for the background build, or run it
yourself: `~/.openjarvis/.scripts/install-rust.sh`, then check the log above. Needs
`build-essential` (installed by the `gpu` phase).

**Installer fails mid-way** — re-run `./setup.sh openjarvis`; it skips finished steps.

**Alternative engine** — OpenJarvis's docs also suggest [Lemonade](https://lemonade-server.ai/)
(engine key `lemonade`, port 13305) for AMD consumer GPUs. Only try it if Ollama can't use the GPU.
