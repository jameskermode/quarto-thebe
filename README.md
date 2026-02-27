# quarto-thebe

A [Quarto](https://quarto.org) extension that makes Python code blocks in Reveal.js slides **editable and executable** against a local Jupyter kernel via [Thebe.js](https://thebe.readthedocs.io/).

No WASM limitations — supports JAX, PyTorch, and any package available in your local Python environment.

## Features

- Static Python code blocks become live, editable cells after connecting to a Jupyter server
- **Shift+Enter** executes the focused cell (like Jupyter)
- Kernel state is shared across all slides
- Works with `format: revealjs` (primary) and `format: html`
- Non-Python blocks (bash, R, etc.) are left untouched
- Presenter controls when to connect via an activate button

## Quick Start

### 1. Install the extension

```bash
quarto add jameskermode/quarto-thebe
```

### 2. Add to your document

````yaml
---
title: "My Lecture"
format: revealjs
filters:
  - quarto-thebe
thebe:
  server-url: "http://localhost:8888"
  server-token: "my-token"
  kernel-name: "python3"
---

## Slide with live code

```python
import numpy as np
print(np.random.randn(3))
```
````

### 3. Start a Jupyter server

```bash
jupyter server \
  --IdentityProvider.token='my-token' \
  --ServerApp.allow_origin='*' \
  --ServerApp.disable_check_xsrf=True \
  --port=8888 \
  --no-browser
```

### 4. Render and present

```bash
quarto render slides.qmd --to revealjs
```

Serve the slides via HTTP (required for kernel connection):

```bash
python3 -m http.server 9000
# Open http://localhost:9000/slides.html
```

Click **Connect Kernel** in the bottom-right corner, then edit and execute cells with Shift+Enter.

## Configuration

All options go under `thebe:` in the document YAML front matter:

| Option | Default | Description |
|---|---|---|
| `server-url` | `http://localhost:8888` | Jupyter server URL |
| `server-token` | `""` | Authentication token |
| `ws-url` | derived from server-url | WebSocket URL (http→ws, https→wss) |
| `kernel-name` | `python3` | Jupyter kernel name |
| `activate` | `button` | `button`, `auto`, or `none` |
| `codemirror-theme` | `default` | CodeMirror editor theme |

## How It Works

**Build time:** A Lua filter reads the `thebe:` config, adds `data-thebe-executable` attributes to Python code blocks, and injects the Thebe.js CDN bundle and configuration into the HTML.

**Runtime:** When the presenter clicks "Connect Kernel", the extension calls `thebe.bootstrap()` which replaces static code blocks with CodeMirror editors connected to the Jupyter kernel. Output appears below each cell.

## Requirements

- **Quarto** >= 1.3.0
- **Jupyter** with a Python kernel (`pip install jupyter`)
- A modern web browser

## Limitations (Phase 1)

This is an MVP. Current limitations:

- Only Python blocks are made executable
- No per-cell opt-in/opt-out (`selector: tagged` mode not yet implemented)
- No `thebe-init` auto-execute cells
- Pre-rendered output may disappear on kernel activation
- No `.ipynb` source testing yet

See `quarto-thebe-spec.md` for the full roadmap (Phases 2 and 3).

## License

MIT
