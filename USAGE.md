# Using OpenJarvis

Everything runs locally on your R9700. Nothing goes to the cloud unless you add a cloud API key.

## Everyday commands

```bash
jarvis                         # interactive chat in the terminal
jarvis ask "your question"     # one question, one answer
jarvis gui                     # browser interface (needs Node 22: WITH_GUI=1 ./setup.sh gui)
jarvis doctor                  # health check: engine, model, native extension
```

## Models

```bash
ollama list                    # models you have
ollama ps                      # what's loaded, and whether it's on the GPU ("100% GPU")
jarvis model list              # models OpenJarvis can see
ollama pull qwen3.5:9b         # get another model
jarvis ask -m qwen3.5:9b "hi"  # use a specific model once
JARVIS_MODEL=qwen3.5:9b ./setup.sh model   # change the default model
```

Rough guide for 32 GB VRAM:

| Model | Size | Speed | Use |
|---|---|---|---|
| `qwen3.5:2b` | ~1.5 GB | very fast | quick tests |
| `qwen3.5:9b` | ~6 GB | fast | everyday chat |
| `qwen3.5:27b` | ~17 GB | good | default here — best quality that fits fully on the GPU |

## Presets (what kind of assistant)

```bash
jarvis init --preset <name> --force
```

| Preset | What it does |
|---|---|
| `chat-simple` | Plain conversation, no tools |
| `code-assistant` | Runs code, reads/writes files, uses the shell |
| `deep-research` | Multi-step research across your indexed documents, with citations |
| `scheduled-monitor` | Agent that runs on a schedule and remembers |
| `morning-digest-linux` | Spoken daily briefing from email, calendar, news |

**`--force` replaces `~/.openjarvis/config.toml`**, which resets the default model. After switching
preset, run `./setup.sh model` again to put `qwen3.5:27b` back.

## Your own documents

```bash
jarvis memory index ~/Documents/notes     # index a folder
jarvis memory search "project deadline"   # search it
```

Then use the `deep-research` preset to ask questions over them.

## Connect email / calendar (optional)

```bash
jarvis connect gdrive          # one Google sign-in covers Gmail, Calendar, Tasks
jarvis digest --fresh          # with the morning-digest preset
```

## Skills

```bash
jarvis skill install hermes:arxiv
jarvis ask "Use the arxiv skill to find recent papers on local LLM inference"
```

## API server (for other apps)

```bash
jarvis serve                   # OpenAI-compatible API on 127.0.0.1:8000
```

Only bind to `0.0.0.0` with an API key set (`OPENJARVIS_API_KEY`); the server refuses to start
unauthenticated on a public address.

## Updating / removing

```bash
# update OpenJarvis
cd ~/.openjarvis/src && git pull \
  && uv pip install --python ~/.openjarvis/.venv/bin/python -e . && cd -
jarvis-uninstall               # remove OpenJarvis
```

Full docs: https://open-jarvis.github.io/OpenJarvis/
