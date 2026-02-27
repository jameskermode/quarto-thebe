# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**quarto-thebe** is a Quarto extension that enables live, editable Jupyter kernel execution within Quarto Reveal.js slides and HTML documents. It integrates the [Thebe](https://thebe.readthedocs.io/) library so that static Python code blocks become editable and executable against a local Jupyter server — no WASM limitations (supports JAX, PyTorch, etc.).

The full specification is in `quarto-thebe-spec.md`.

## Architecture

Two-phase design:

1. **Build time (Lua filter):** Transforms code blocks in the Pandoc AST, adding `data-thebe-executable` and `data-language` attributes. Injects Thebe JS bundle and configuration into the document header via `quarto.doc.include_text("in-header", ...)`.

2. **Runtime (JS/CSS):** Activate button triggers `thebe.bootstrap()`. Manages kernel connection, status indicator, Shift+Enter execution, and reveal.js integration.

```
.qmd/.ipynb → quarto render (Lua filter transforms AST) → slides.html (with Thebe) → browser connects to local Jupyter server
```

## Extension Structure

```
_extensions/quarto-thebe/
├── _extension.yml          # Extension metadata, declares filters + format contributions
├── quarto-thebe.lua        # Core Lua filter: reads thebe: YAML config, transforms CodeBlocks, injects header
├── quarto-thebe.js         # Runtime: activate button, thebe.bootstrap(), reveal.js keyboard shortcuts, status indicator
└── quarto-thebe.css        # Styling: button positioning, CodeMirror sizing for slides, output areas, status dot
```

## Build & Test Commands

```bash
# Render example slides (revealjs)
quarto render example.qmd --to revealjs

# Render handout (html, Thebe should not activate)
quarto render example.qmd --to html

# Install extension locally for testing
quarto add . --no-prompt

# Start Jupyter server for live testing
jupyter server --ServerApp.token='lecture-token' --ServerApp.allow_origin='*' --ServerApp.disable_check_xsrf=True --port=8888 --no-browser

# Or use the helper script
bash serve-lecture.sh [port] [token] [slides-file]
```

## Key Technical Decisions

- **Custom selector:** Uses `pre[data-thebe-executable]` instead of default `data-executable` to avoid conflicts with other extensions.
- **Header injection:** Uses `quarto.doc.include_text()` Lua API rather than a static template file, allowing dynamic configuration from YAML.
- **Activation default:** `button` mode (not auto) — gives presenter control.
- **Pre-rendered output:** Start with `predefinedOutput: true`; accept output may need re-execution on activation.
- **CSS scoping:** Must use targeted selectors with `!important` to override Thebe's injected JupyterLab CSS classes (`jp-OutputArea`, `jp-RenderedHTML`, etc.) within reveal.js.
- **Reveal.js detection:** JS checks if `Reveal` is defined before using reveal.js APIs, so the extension degrades gracefully for `format: html`.

## User Configuration

In document YAML under `thebe:` key with defaults:
- `server-url`: `"http://localhost:8888"`
- `server-token`: `""` (empty)
- `ws-url`: derived from server-url (http→ws)
- `kernel-name`: `"python3"`
- `activate`: `"button"` (button | auto | none)
- `selector`: `"all"` (all | tagged)
- `codemirror-theme`: `"default"`

Per-cell control via `#|` comments: `thebe: false` (opt-out), `thebe: true` (opt-in), `thebe-init: true` (auto-execute on connect).

## Implementation Phases

**Phase 1 (MVP):** Extension scaffold, Lua filter config+injection, data attributes on Python blocks, basic activate button, minimal CSS.

**Phase 2 (Lecture-ready):** Pre-rendered output handling, tagged selector mode, thebe-init auto-execute, Shift+Enter binding, status indicator, projected-slide CSS.

**Phase 3 (Robust):** .ipynb source support, complex outputs (matplotlib, ipywidgets), edge cases, documentation.

## Dependencies

- **Quarto** >= 1.3.0
- **Thebe.js** loaded from CDN (`https://unpkg.com/thebe@latest/lib/index.js`)
- **Jupyter server** with appropriate kernel (user's local installation)
