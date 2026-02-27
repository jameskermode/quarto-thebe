# quarto-thebe: Live Jupyter Kernel Execution in Quarto Reveal.js Slides

## Specification Document

**Author:** James Kermode / Claude  
**Date:** 2026-02-27  
**Status:** Draft  
**Purpose:** Spec for implementation with Claude Code

---

## 1. Problem Statement

Quarto can render Jupyter notebooks to reveal.js slides (for lectures) and HTML/PDF (for handouts) from the same source. However, the rendered slides contain **static** code and output — there is no way to edit and re-execute code live during a lecture.

Existing solutions either require WASM (quarto-live/Pyodide — can't run JAX, PyTorch, etc.) or are unmaintained (RISE, jupyterlab-rise). The `thebe` library from the Jupyter/Executable Books project can turn static HTML code blocks into live, editable cells connected to a real Jupyter kernel, but no Quarto integration exists.

## 2. Goal

Build a Quarto extension called `quarto-thebe` that:

1. Works with `format: revealjs` (primary target) and ideally `format: html` too
2. Makes Python code blocks in rendered output **editable and executable** via Thebe
3. Connects to a **local Jupyter server** (not Binder — we need full package support including JAX)
4. Requires minimal changes to existing `.ipynb` / `.qmd` source files
5. Preserves the existing handout rendering workflow (Thebe only activates in revealjs/HTML output)

## 3. Architecture Overview

```
┌─────────────────┐     quarto render      ┌──────────────────────┐
│  source.qmd     │ ───────────────────────>│  slides.html         │
│  (or .ipynb)    │                         │  + thebe JS/CSS      │
│                 │                         │  + activate button   │
└─────────────────┘                         └──────────┬───────────┘
                                                       │
                                            browser connects via
                                            Jupyter REST API + WS
                                                       │
                                            ┌──────────▼───────────┐
                                            │  jupyter server      │
                                            │  (local, port 8888)  │
                                            │  with JAX kernel     │
                                            └──────────────────────┘
```

The extension has two parts:
- **Build time (Lua filter):** Transforms code blocks in the Pandoc AST to add `data-executable` and `data-language` attributes that Thebe expects
- **Runtime (JS/CSS):** Injects Thebe's JS bundle and configuration, plus an activate button and connection status UI

## 4. Extension Structure

```
quarto-thebe/
├── _extensions/
│   └── quarto-thebe/
│       ├── _extension.yml        # Extension metadata and registration
│       ├── quarto-thebe.lua      # Lua filter: transforms code blocks
│       ├── quarto-thebe.js       # Runtime: Thebe bootstrap + UI logic
│       └── quarto-thebe.css      # Styling for Thebe cells in reveal.js
├── example.qmd                   # Demo/test document
├── README.md
└── LICENSE
```

## 5. Detailed Component Specs

### 5.1 `_extension.yml`

```yaml
title: quarto-thebe
author: James Kermode
version: 0.1.0
quarto-required: ">=1.3.0"
contributes:
  filters:
    - quarto-thebe.lua
  formats:
    revealjs:
      include-in-header:
        - file: quarto-thebe-header.html
      css:
        - quarto-thebe.css
    html:
      include-in-header:
        - file: quarto-thebe-header.html
      css:
        - quarto-thebe.css
```

The `quarto-thebe-header.html` file injects the Thebe JS bundle and configuration script. This approach (rather than using `revealjs-plugins`) is preferred because Thebe is not a reveal.js plugin — it operates on the DOM independently.

### 5.2 `quarto-thebe-header.html`

This is an HTML fragment injected into `<head>`. It loads the Thebe JS and sets up configuration:

```html
<script type="text/x-thebe-config">
{
  requestKernel: true,
  kernelOptions: {
    name: "${kernel-name}",
    serverSettings: {
      "baseUrl": "${server-url}",
      "token": "${server-token}",
      "wsUrl": "${ws-url}"
    }
  },
  codeMirrorConfig: {
    theme: "${codemirror-theme}",
    mode: "python"
  },
  selector: "pre[data-thebe-executable]",
  predefinedOutput: true
}
</script>
<script src="https://unpkg.com/thebe@latest/lib/index.js"></script>
```

**Important:** The `${...}` values above are placeholders — the Lua filter should generate this HTML with actual values from the document YAML metadata. Use `selector: "pre[data-thebe-executable]"` (a custom attribute) rather than the default `data-executable` to avoid conflicts with any other extensions.

The `predefinedOutput: true` option tells Thebe to preserve existing rendered output in the cells until the user explicitly runs them. This is critical for the lecture workflow — slides load with pre-rendered output visible, and the presenter can choose to re-execute interactively.

### 5.3 `quarto-thebe.lua` — The Lua Filter

This is the core of the extension. It needs to:

#### 5.3.1 Read configuration from YAML metadata

The user configures the extension in their document YAML:

```yaml
---
title: "My Lecture"
format: live-revealjs   # or use filters directly
thebe:
  server-url: "http://localhost:8888"
  server-token: "my-token"
  ws-url: "ws://localhost:8888"
  kernel-name: "python3"
  activate: auto          # auto | button | none
  codemirror-theme: "default"
  selector: "all"         # all | tagged
---
```

Default values:
- `server-url`: `"http://localhost:8888"`
- `server-token`: `""` (empty — assumes token auth disabled or passed via URL)
- `ws-url`: derived from `server-url` by replacing `http` with `ws`
- `kernel-name`: `"python3"`
- `activate`: `"button"` (show an activate button; `"auto"` bootstraps on load)
- `codemirror-theme`: `"default"`
- `selector`: `"all"` (make all Python code blocks live; `"tagged"` requires explicit opt-in)

#### 5.3.2 Transform code blocks

The filter walks the Pandoc AST looking for `CodeBlock` elements. For each code block:

**When `selector: "all"`:**
- If the block has class `python` (or `{python}`), mark it as executable
- Skip blocks with class `no-thebe` or attribute `thebe="false"`

**When `selector: "tagged"`:**
- Only mark blocks that have class `thebe` or attribute `thebe="true"`

**Transformation:**
Quarto renders Python code blocks into HTML like:
```html
<div class="sourceCode" id="cb1">
  <pre class="sourceCode python">
    <code class="sourceCode python">
      <span>...</span>
    </code>
  </pre>
</div>
```

Thebe expects:
```html
<pre data-thebe-executable="true" data-language="python">
  code text here
</pre>
```

The Lua filter should add the appropriate attributes to the CodeBlock AST node. Pandoc will then emit these as HTML attributes. Specifically:

```lua
-- For each CodeBlock that should be live:
block.attributes["data-thebe-executable"] = "true"
block.attributes["data-language"] = "python"
```

**Handling pre-rendered output:**
When Quarto renders a notebook, code cell output appears after the code block (as images, text, etc.). Thebe's `predefinedOutput: true` option will look for output elements adjacent to code cells. The filter may need to wrap output in a `<div class="thebe-output">` for Thebe to recognise it.

This is the trickiest part and will need experimentation. Options:
1. Let Thebe's default output detection work (it looks for sibling elements after the code block)
2. Wrap code+output pairs in a container div via the Lua filter
3. Accept that pre-rendered output may disappear on activation and the user re-runs cells

**Recommendation:** Start with option 3 (simplest) and iterate toward option 1 or 2 if needed.

#### 5.3.3 Inject the header HTML

The Lua filter should also be responsible for generating the `quarto-thebe-header.html` content with the actual configuration values substituted in, or alternatively, generate it as a `Meta` modification that Quarto picks up.

A cleaner approach: use `quarto.doc.include_text("in-header", html_string)` from the Quarto Lua API to inject the header at filter time. This avoids needing a separate template file and allows dynamic configuration.

```lua
function Meta(meta)
  local config = meta.thebe or {}
  local server_url = pandoc.utils.stringify(config["server-url"] or "http://localhost:8888")
  -- ... read other config ...
  
  local header_html = string.format([[
    <script type="text/x-thebe-config">
    {
      requestKernel: true,
      kernelOptions: {
        name: "%s",
        serverSettings: {
          "baseUrl": "%s",
          "token": "%s"
        }
      },
      selector: "pre[data-thebe-executable]",
      predefinedOutput: true
    }
    </script>
    <script src="https://unpkg.com/thebe@latest/lib/index.js"></script>
  ]], kernel_name, server_url, server_token)
  
  quarto.doc.include_text("in-header", header_html)
end
```

### 5.4 `quarto-thebe.js` — Runtime Logic

This script runs in the browser and handles:

#### 5.4.1 Activate button

Creates a floating button (or toolbar element) that triggers `thebe.bootstrap()`:

```javascript
document.addEventListener('DOMContentLoaded', function() {
  // Read config from meta tag or data attribute set by Lua filter
  const config = window.quartoThebeConfig || {};
  
  if (config.activate === 'auto') {
    // Auto-bootstrap on page load
    thebeBootstrap();
  } else if (config.activate !== 'none') {
    // Create activate button
    createActivateButton();
  }
});

function createActivateButton() {
  const btn = document.createElement('button');
  btn.id = 'thebe-activate-btn';
  btn.innerHTML = '▶ Connect Kernel';
  btn.addEventListener('click', thebeBootstrap);
  document.body.appendChild(btn);
}

function thebeBootstrap() {
  const btn = document.getElementById('thebe-activate-btn');
  if (btn) {
    btn.innerHTML = '⟳ Connecting...';
    btn.disabled = true;
  }
  
  thebe.bootstrap().then(() => {
    if (btn) {
      btn.innerHTML = '● Connected';
      btn.classList.add('thebe-connected');
    }
  }).catch(err => {
    if (btn) {
      btn.innerHTML = '✕ Failed - Retry';
      btn.disabled = false;
    }
    console.error('Thebe connection failed:', err);
  });
}
```

#### 5.4.2 Reveal.js integration

When used with reveal.js, the script should:

- **Position the activate button** in the reveal.js controls area (bottom-right) or as a fixed overlay, not inside a slide
- **Handle slide transitions** — Thebe cells should remain connected across slides (they share a kernel)
- **Keyboard shortcuts** — Consider adding a shortcut (e.g., `Shift+Enter`) to execute the current slide's code cell, consistent with Jupyter conventions. This requires hooking into reveal.js's keyboard handling:

```javascript
Reveal.addKeyBinding({keyCode: 13, key: 'Enter', description: 'Execute code cell'}, function() {
  // Only when Shift is held
  // Find the active Thebe cell on the current slide and execute it
});
```

**Note:** This reveal.js integration code should check whether `Reveal` is defined before attempting to use it, so the extension degrades gracefully when used with `format: html`.

#### 5.4.3 Status indicator

A small indicator (e.g., coloured dot) showing kernel connection status:
- Grey: not connected
- Yellow: connecting
- Green: connected and idle
- Orange: kernel busy (executing)

This should be unobtrusive — perhaps in the corner of the slide or next to the activate button.

### 5.5 `quarto-thebe.css` — Styling

Critical CSS to make Thebe cells look good inside reveal.js slides:

```css
/* Activate button positioning */
#thebe-activate-btn {
  position: fixed;
  bottom: 16px;
  right: 16px;
  z-index: 100;
  padding: 8px 16px;
  border-radius: 4px;
  border: 1px solid #ccc;
  background: #f8f8f8;
  cursor: pointer;
  font-size: 14px;
  font-family: system-ui, sans-serif;
  transition: all 0.2s;
}

#thebe-activate-btn:hover {
  background: #e8e8e8;
}

#thebe-activate-btn.thebe-connected {
  background: #d4edda;
  border-color: #28a745;
  cursor: default;
}

/* Override Thebe's default styling to work within reveal.js */
.reveal .thebe-input {
  font-size: 0.7em !important;  /* Code needs to be readable on projected slides */
}

/* Ensure CodeMirror editor fits within slide constraints */
.reveal .CodeMirror {
  max-height: 400px;
  overflow-y: auto;
  font-size: 0.65em;
  border: 1px solid #ddd;
  border-radius: 4px;
}

/* Output area styling */
.reveal .jp-OutputArea {
  max-height: 300px;
  overflow-y: auto;
  margin-top: 8px;
}

/* Don't let Thebe's CSS break reveal.js layout */
.reveal section .thebe-input,
.reveal section .jp-OutputArea {
  text-align: left;
}

/* Status indicator */
.thebe-status {
  position: fixed;
  bottom: 16px;
  right: 200px;
  z-index: 100;
  width: 10px;
  height: 10px;
  border-radius: 50%;
  background: #999;
}

.thebe-status.connected { background: #28a745; }
.thebe-status.busy { background: #ffc107; }
.thebe-status.error { background: #dc3545; }
```

**Key challenge:** Thebe injects JupyterLab CSS classes (`jp-OutputArea`, `jp-RenderedHTML`, etc.) which may conflict with reveal.js styles. The CSS will need careful scoping and `!important` overrides. This will require iterative testing.

## 6. User-facing Configuration

### 6.1 Document YAML

```yaml
---
title: "Machine Learning for Materials Science"
format: revealjs
jupyter: python3
execute:
  echo: true       # Show code in slides
thebe:
  server-url: "http://localhost:8888"
  server-token: ""
  kernel-name: "python3"
  activate: button  # button | auto | none
  selector: all     # all | tagged
---
```

### 6.2 Per-cell opt-out

When `selector: all`, opt out individual cells:

````markdown
```{python}
#| thebe: false
# This cell stays static
import this
```
````

### 6.3 Per-cell opt-in

When `selector: tagged`, opt in individual cells:

````markdown
```{python}
#| thebe: true
# This cell becomes live
import jax
print(jax.devices())
```
````

### 6.4 Hidden setup cells

For cells that should execute but not be visible (e.g., imports):

````markdown
```{python}
#| echo: false
#| thebe: true
#| thebe-init: true
import jax
import jax.numpy as jnp
```
````

Cells with `thebe-init: true` should be auto-executed when the kernel connects, before any user interaction. The Lua filter should add `data-thebe-init="true"` to these blocks, and the JS runtime should detect and execute them on bootstrap.

## 7. Lecture Workflow

### 7.1 Preparing lectures

1. Author content in Jupyter notebooks (`.ipynb`) as currently done
2. Add `thebe:` configuration to Quarto YAML front matter
3. `quarto render lecture.ipynb --to revealjs` → `lecture.html` (slides with Thebe)
4. `quarto render lecture.ipynb --to html` → `lecture-handout.html` (static handout, Thebe ignored)

### 7.2 Delivering a lecture

1. Start Jupyter server: `jupyter server --ServerApp.token='my-token' --ServerApp.allow_origin='*' --port=8888`
   - **CORS note:** `--ServerApp.allow_origin='*'` is needed because the slides HTML is served from a different origin (file:// or a local HTTP server) than the Jupyter server. For `jupyter notebook` (classic), use `--NotebookApp.allow_origin='*'` and `--NotebookApp.token=...` instead.
   - Alternatively, serve the slides through Jupyter's own HTTP server to avoid CORS entirely.
2. Open `lecture.html` in browser
3. Click "Connect Kernel" (or auto-connects)
4. Present slides; edit and execute code live as needed
5. Shift+Enter executes the focused cell

### 7.3 Helper script

Provide a convenience script `serve-lecture.sh`:

```bash
#!/bin/bash
# Start Jupyter and open slides
PORT=${1:-8888}
TOKEN=${2:-"lecture-token"}
SLIDES=${3:-"lecture.html"}

# Start Jupyter server in background
jupyter server \
  --ServerApp.token="$TOKEN" \
  --ServerApp.allow_origin='*' \
  --ServerApp.disable_check_xsrf=True \
  --port=$PORT \
  --no-browser &

JUPYTER_PID=$!
echo "Jupyter server started (PID: $JUPYTER_PID) on port $PORT"

# Wait for server to be ready
sleep 2

# Open slides
open "$SLIDES" 2>/dev/null || xdg-open "$SLIDES" 2>/dev/null

# Trap to clean up
trap "kill $JUPYTER_PID 2>/dev/null" EXIT

echo "Press Ctrl+C to stop"
wait $JUPYTER_PID
```

## 8. Known Risks and Mitigations

| Risk | Likelihood | Mitigation |
|------|-----------|------------|
| Thebe CSS conflicts with reveal.js | High | Scoped CSS, `!important` overrides, iterative testing |
| Thebe doesn't recognise Quarto's code block HTML structure | High | May need to restructure HTML in Lua filter or post-process with JS |
| Pre-rendered output disappears on Thebe activation | Medium | Use `predefinedOutput: true`; if insufficient, accept re-run |
| CORS issues connecting to local Jupyter | Medium | Document server flags clearly; provide helper script |
| Thebe library is large / slow to load | Low | Load async; only on revealjs format |
| CodeMirror version conflicts | Medium | Thebe bundles its own CodeMirror; may conflict with reveal.js code highlighting |
| Keyboard shortcut conflicts with reveal.js | Low | Use Shift+Enter (not used by reveal.js) |

## 9. Implementation Plan

### Phase 1: Minimal viable extension
1. Create extension scaffold (`_extension.yml`, Lua filter skeleton)
2. Lua filter: read `thebe:` config from YAML, inject Thebe JS/CSS into header
3. Lua filter: add `data-thebe-executable` to all Python code blocks
4. JS: create activate button that calls `thebe.bootstrap()`
5. CSS: basic styling to make it not look broken
6. Test with a simple `.qmd` file and local Jupyter server

### Phase 2: Polish for lectures
1. Handle pre-rendered output properly
2. Add `selector: tagged` mode and per-cell opt-in/opt-out
3. Add `thebe-init` cells for auto-execution of setup code
4. Add Shift+Enter keyboard binding
5. Add kernel status indicator
6. Tune CSS for projected slides (font sizes, contrast)

### Phase 3: Robustness
1. Test with `.ipynb` source files (not just `.qmd`)
2. Test with complex outputs (matplotlib plots, rich HTML, ipywidgets)
3. Handle edge cases (multiple kernels, kernel restart, network failures)
4. Test handout rendering is unaffected
5. Document everything

## 10. Testing Checklist

- [ ] Extension installs with `quarto add`
- [ ] `quarto render` succeeds for revealjs format
- [ ] `quarto render` succeeds for html format (handouts)
- [ ] Handout output has no Thebe artifacts
- [ ] Activate button appears in slides
- [ ] Clicking activate connects to local Jupyter server
- [ ] Code cells become editable after activation
- [ ] Shift+Enter executes the focused cell
- [ ] Output appears below the cell
- [ ] Matplotlib plots render correctly
- [ ] Rich HTML output renders correctly
- [ ] Cell execution state persists across slides (shared kernel)
- [ ] `thebe: false` cells remain static
- [ ] `thebe-init` cells auto-execute on connect
- [ ] Slides render correctly with Thebe active (no layout breakage)
- [ ] Works when served via `file://` protocol
- [ ] Works when served via HTTP
- [ ] `serve-lecture.sh` script works end-to-end

## 11. References

- **Thebe docs:** https://thebe.readthedocs.io/
- **Thebe repo:** https://github.com/jupyter-book/thebe
- **Thebe local server config example:** Use `serverSettings` with `baseUrl` and `token` in `kernelOptions`
- **Quarto extension guide (revealjs plugins):** https://quarto.org/docs/extensions/revealjs.html
- **Quarto Lua filter API:** https://quarto.org/docs/extensions/filters.html
- **Quarto Lua API (doc includes):** `quarto.doc.include_text(location, text)`
- **Quarto revealjs HTML structure:** Code blocks render as `<div class="sourceCode"><pre class="sourceCode python"><code>...</code></pre></div>`
- **Feature request on Quarto:** https://github.com/quarto-dev/quarto-cli/discussions/5573
- **Thebe configuration:** `<script type="text/x-thebe-config">{ ... }</script>` block
- **Jupyter server CORS:** `--ServerApp.allow_origin='*'` or use token auth (which allows cross-origin by default in recent Jupyter versions)
