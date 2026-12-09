# OpenJarvis on Ubuntu + AMD Radeon AI PRO R9700

Setup kit for [OpenJarvis](https://github.com/open-jarvis/OpenJarvis), a local-first personal AI
assistant, on an Ubuntu PC with an AMD Radeon AI PRO R9700 (32 GB). Models run on the GPU through
Ollama; nothing goes to the cloud by default.

## Hand it to your agent

Clone this repo on the Ubuntu PC, open your coding agent (Claude Code, etc.) in it, and say:

> Follow AGENTS.md and set up OpenJarvis on this machine.

`AGENTS.md` is the step-by-step runbook with checks and troubleshooting. `CLAUDE.md` points to it.

## Or do it yourself

```bash
git clone <this repo> && cd <this repo>
chmod +x setup.sh
./setup.sh             # all phases; add WITH_GUI=1 for the browser UI
```

You'll be asked for your sudo password. If it tells you to log out or reboot (new kernel, or GPU
group permissions), do that and run `./setup.sh` again — finished steps are skipped.

When `./setup.sh verify` says **All checks passed**:

```bash
jarvis                 # start chatting
```

## Files

| File | What it is |
|---|---|
| `setup.sh` | The installer. Phases: `preflight`, `gpu`, `ollama`, `openjarvis`, `model`, `gui`, `verify` |
| `AGENTS.md` | Instructions for an AI agent doing the setup, incl. troubleshooting |
| `USAGE.md` | How to use OpenJarvis once it's installed |
| `CLAUDE.md` | Points Claude Code at `AGENTS.md` |

## What gets installed

- Build tools (`build-essential`), user added to `render`/`video` groups
- Ollama (AMD ROCm build) as a systemd service on `localhost:11434`
- OpenJarvis via its official installer into `~/.openjarvis`, `jarvis` in `~/.local/bin`
  (install analytics turned off)
- Rust toolchain (for OpenJarvis's native extension, built in the background)
- Models `qwen3.5:2b` and `qwen3.5:27b`
- Optional: Node.js 22 for `jarvis gui`

To use your own fork of OpenJarvis: `OPENJARVIS_REPO_URL=https://github.com/<you>/OpenJarvis.git ./setup.sh`
