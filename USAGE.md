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

### Swift Qwen4-35B-A3B (optional)

The [original model](https://huggingface.co/ukisai/Swift-Qwen4-35B-A3B) is 114 GB BF16 and
cannot fit in one 32 GB R9700. This repo uses the creator's
[GSQ-RCO GGUF](https://huggingface.co/ukisai/Swift-Qwen4-35B-A3B-GSQ-RCO-GGUF), `IQ3_XXS`:
about 56.5 GB on SSD, with about 14 GB of model weights on GPU. The ~41 GB n-gram shard is
memory-mapped from SSD, so use a fast SSD and leave room for context and other workloads.

```bash
./setup.sh swift             # pull from Hugging Face into Ollama; make OpenJarvis default
./setup.sh verify            # check the model and GPU offload
jarvis ask "Explain this code" # uses the configured Swift model
```

For the higher-quality `IQ3_S` tier (~57.6 GB disk, ~15 GB GPU weights), set
`SWIFT_MODEL=hf.co/ukisai/Swift-Qwen4-35B-A3B-GSQ-RCO-GGUF:IQ3_S ./setup.sh swift`.
These sizes come from the publisher's model card. They don't guarantee Ollama will load the
split GGUF on your installed Ollama version; check the actual `ollama run` and `ollama ps` output.
The creator recommends `xhigh` reasoning effort; Ollama may not expose every llama.cpp option.

If Ollama rejects the split model, use a current GPU-enabled `llama-server` build with Qwen4
support. The creator's tested command is:

```bash
llama-server -hf ukisai/Swift-Qwen4-35B-A3B-GSQ-RCO-GGUF:IQ3_XXS \
  --host 127.0.0.1 --port 8080 --jinja -fa on -ngl 99 -c 32768 \
  --reasoning-effort xhigh
```

Then set `[engine] default = "llamacpp"`, `[engine.llamacpp] host = "http://127.0.0.1:8080"`,
and `[intelligence] default_model` to the model ID returned by
`curl http://127.0.0.1:8080/v1/models` in `~/.openjarvis/config.toml`. Build llama.cpp with
ROCm/HIP for the R9700; a CPU-only build won't use the card. Keep Ollama available for the
small starter model. The [OpenJarvis engine docs](https://open-jarvis.github.io/OpenJarvis/architecture/engine/)
describe its llama.cpp connection.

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
