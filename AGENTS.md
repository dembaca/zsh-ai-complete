# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A zsh plugin that provides local-LLM-powered shell completion. The user types a free-text intent, presses **Ctrl+X Ctrl+X**, and a suggested command appears as POSTDISPLAY ghost text. The suggestion is never auto-executed — the user must explicitly accept it.

Talks to any OpenAI-compatible endpoint (default: `http://127.0.0.1:8000/v1`, designed for [oMLX](https://omlx.ai/)).

## Running and testing

```bash
# Run safety pattern tests (no external deps)
./tests/test_safety.sh

# Run response-normalization tests (reasoning traces, fences, prose)
./tests/test_response.sh

# CLI smoke test (requires a running LLM endpoint)
AI_COMPLETE_MODEL=your-model ./bin/ai-complete "list pdf files here"
```

There is no build step. The plugin is pure bash/zsh — no compilation, no package manager.

## Architecture

The plugin has two layers that communicate only via subprocess + exit code:

**`bin/ai-complete`** (bash) — the stateless CLI:
1. Sources `lib/context.sh` to build a context block (cwd, git state, recent history, OS)
2. Sends a `POST /v1/chat/completions` request via `curl` + `jq`
3. Sources `lib/response.sh` to normalize the response (reasoning traces, markdown fences, language tags) and to reject prose
4. Sources `lib/safety.sh` to pattern-match against `lib/dangerous.patterns`
5. Exits `0` (clean), `2` (command on stdout but safety warning on stderr), or `1` (error)

**`zsh-ai-complete.plugin.zsh`** — the ZLE layer (repo-root entry point for Oh My Zsh):
- Oh My Zsh loads `$ZSH_CUSTOM/plugins/zsh-ai-complete/zsh-ai-complete.plugin.zsh` when the plugin name is in `plugins=(...)`
- `AI_COMPLETE_ROOT` defaults to the directory containing this file (the clone/repo root)
- On first load, copies `config/default.env` → `~/.config/zsh-ai-complete/config.env` if missing
- Wraps `accept-line`, `expand-or-complete`, `forward-char`, `self-insert`, `backward-delete-char`, `send-break` using `_ai_complete_wrap` / `_ai_complete_call_orig` to chain without clobbering fzf-tab or other plugins
- State machine: `_AI_COMPLETE_PENDING` tracks whether a ghost suggestion is displayed; all bound keys check this first
- Ghost text lives in `POSTDISPLAY`; style applied via `region_highlight`
- `AI_COMPLETE_MODE=ghost` (default) vs `replace` (direct buffer swap) are both supported

**`lib/context.sh`** — pure bash, no side effects; reads `$PWD`, `git`, `$HISTFILE`, `ls`

**`lib/response.sh`** — pure bash string ops, bash 3.2 compatible. Unwraps fences, drops trailing commentary, strips a closed `<think>` trace (including the template-prefill case where only the closing tag appears). Exit `3` means "emitted, but this doesn't look like a command" — the text still goes to stdout and `bin/ai-complete` turns it into an exit-2 warning, so a model going off the rails stays visible. Exit `1` is only for an empty reply. Reasoning models are not a supported setup (see README).

**`lib/dangerous.patterns`** — TSV: `label<TAB>bash-ERE`. Parsed line-by-line in `safety.sh`. Extend this file to add new warn patterns.

## Key design constraints

- **Ghost text is never auto-run** — `ai-complete-accept-line` only moves the suggestion into `BUFFER`; the user must press Enter again
- **Safety warns but never blocks** — exit code 2 means "inserted with visual warning", not "rejected". The same applies to a reply that doesn't look like a command: show it flagged, never swallow it
- **Reentrancy guard** — `_AI_COMPLETE_IN_ORIG` prevents FUNCNEST when other plugins call the same widget names internally
- **`_ai_complete_wrap` is idempotent** — safe to re-source the plugin (e.g., after `source ~/.zshrc`)

## Configuration

User config lives at `~/.config/zsh-ai-complete/config.env` (XDG-aware). Created automatically on first plugin load, or by `install.sh` (non-OMZ path).

`AI_COMPLETE_MODEL` has no default and must be set. All other variables have defaults in the plugin file.
