# omni
A multipurpose **Eggdrop Tcl** utility and AI-assisted IRC script for `#your-chan` on DALnet.
# omni.tcl

A multipurpose **Eggdrop Tcl** utility and AI-assisted IRC script for `#YOUR-CHAN` on DALnet, designed around `curl`-based HTTPS calls (no `tcltls` required), IRCCloud `:shortcode:` emojis, and a standalone CLI mode for testing.

## Features

- **Media & Info:** `.yt` (YouTube oEmbed + HTML fallback), `.weather` (`wttr.in` plain-text format), `.google` / `.search` (DuckDuckGo Instant Answer), `.wiki` (Wikipedia summary), `.define` (dictionary lookup)
- **Utilities:** `.calc` (guarded math `expr`), `.shorten` (TinyURL), `.ip` (geolocation), `.hash` (`md5`, `sha1`, `sha256`, `sha512` via `openssl`), `.time` (local + UTC)
- **AI Assistant:** `.code` / `.ai` (OpenAI-compatible chat completions; configured for Groq by default via `OMNI_AI_URL`, `OMNI_AI_KEY`, and `OMNI_AI_MODEL`)
- **Channel Guard:** Pub binds restricted to `#your-chan`
- **Dual Mode:** Runs inside Eggdrop or directly from the shell for quick debugging

## Requirements

- Eggdrop (or `tclsh` for CLI mode)
- `curl`
- `openssl` (for `.hash`)

## Installation

1. Copy `omni.tcl` into your Eggdrop `scripts/` directory.
2. Set environment variables (recommended over editing secrets in the file):
   ```bash
   export OMNI_AI_URL="[https://api.groq.com/openai/v1/chat/completions](https://api.groq.com/openai/v1/chat/completions)"
   export OMNI_AI_KEY="your_groq_api_key_here"
   export OMNI_AI_MODEL="openai/gpt-oss-120b"
