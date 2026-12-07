# AGENTS.md

Local OpenAI-compatible speech-to-text server wrapping
[mlx-audio](https://github.com/Blaizzy/mlx-audio) on Apple Silicon —
exposes `/v1/audio/transcriptions`, default model Cohere Transcribe 2.
End-user usage is in the README; this file is only the context worth
reloading every session. (CLAUDE.md is a symlink to this file.)

## Run it

```
stt-server --start | --stop | --restart | --status | --logs
stt-server --model [name]
```

Shell alias → `scripts/stt-server`; listens on `127.0.0.1:18765` and
keeps the model resident while up. Before reporting or stopping the
cached PID, the wrapper verifies its command and working directory and
discards stale PID files. Its focused regression test is
`scripts/test-stt-server-wrapper.sh`. The alias hard-codes an absolute
path, so re-run `./scripts/install-aliases.sh` if you move the repo.

Also starts at login via LaunchAgent `com.mlx-stt-server`, installed by
`scripts/install-launch-agent.sh` (job output:
`~/.cache/mlx-stt-server/launchd.log`). launchd has no shell
environment, so the installer pins the concrete Python interpreter and
ffmpeg's directory into the plist at install time — re-run it too after
moving the repo, switching Python, or relocating ffmpeg. The plist
needs `AbandonProcessGroup` because the wrapper daemonizes via nohup
and exits; without it launchd kills the server on job exit.

## Models

The server runs one model per process, set by `server.py --model`. The
`model` field of a request is ignored, so clients keep working across a
switch. `stt-server --model <name>` saves the choice to
`~/.config/mlx-stt-server/model` and restarts a running server on it;
`stt-server --model` shows it. `STT_SERVER_MODEL`, when set, wins over
the saved choice.

`<name>` is a short name or a Hugging Face repo ID. The short names
live in `resolve_model()` in `scripts/stt-server`: `cohere-2`
(`mlx-community/cohere-transcribe-2.0-bf16`, the default) and `cohere-1`
(`CohereLabs/cohere-transcribe-03-2026`, gated on Hugging Face). The
default is written in two places that must agree: `DEFAULT_MODEL` in
`server.py` and the `MODEL_NAME` fallback in `scripts/stt-server`.

For a model whose `generate()` takes `transcript_mode` (Cohere
Transcribe 2), `server.py` passes `"clean"`, which leaves out fillers
and repeated words. The model's own default, `"verbatim"`, keeps them.

## Memory footprint

Steady state is ~4.4 GB with `cohere-2` and ~4.3 GB with `cohere-1`,
nearly all of it model weights resident in unified memory. It stays
flat because `server.py` calls `mx.clear_cache()` after every request;
MLX's buffer cache is otherwise bounded only by a limit near total
system RAM, and variable-length audio grows it by gigabytes, which then
swaps and causes multi-second first requests after idle. Check with
`top -l 1 -pid $(cat ~/.cache/mlx-stt-server/server.pid) -stats mem`
(`ps` rss under-reports Metal memory). A footprint well past ~5 GB
means the clear_cache call has regressed.

## Dependency: mlx-audio

Dependencies live in the repo's `.venv` (`pip install -r
requirements.txt`). The wrapper and the LaunchAgent installer both use
`.venv/bin/python` when it exists. To hack on mlx-audio locally, point
pip at the checkout in `~/mlx/mlx-audio/`:
`pip install -e ~/mlx/mlx-audio[stt,server]`.

Cohere Transcribe 2 needs mlx-audio 0.6.10 or later. Known-good
versions: mlx 0.32.5 + mlx-audio 0.6.10 (with transformers 5.26.0,
numpy 2.5.5, uvicorn 0.56.0), verified with both Cohere models. Verify
any other combination with `scripts/verify-auth.sh` before relying on
it: mlx 0.32.0 + mlx-audio 0.4.5 failed every request with
`RuntimeError: There is no Stream(cpu, 2) in current thread`. The older
set mlx 0.31.1 + mlx-audio 0.4.2 works for `cohere-1` only.

## Auth

Optional bearer token. With no key file at
`~/.config/mlx-stt-server/api-key` (or `$MLX_STT_API_KEY_FILE`), all
endpoints are open (local mode); a valid key file turns auth on
automatically. Test suite: `scripts/verify-auth.sh`. It runs `python`
and `uvicorn` from `PATH`, so activate `.venv` first, and it stops the
running server, so finish with `stt-server --start`.

## Dictation client (Spokenly)

Base URL is the host only — `http://127.0.0.1:18765` — **not** the `/v1`
suffix; Spokenly appends `/v1/audio/transcriptions` itself. (Plain
`openai` SDK clients *do* want `/v1`.) The Model field can hold any
non-empty string.
