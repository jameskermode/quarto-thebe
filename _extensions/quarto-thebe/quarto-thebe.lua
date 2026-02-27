-- quarto-thebe.lua: Lua filter for the quarto-thebe extension
-- Transforms Python code blocks for Thebe.js live execution

local thebe_config = {}
local has_python_blocks = false

function Meta(meta)
  if not quarto.doc.is_format("html") then
    return
  end

  local config = meta.thebe or {}

  thebe_config.server_url = pandoc.utils.stringify(config["server-url"] or "http://localhost:8888")
  thebe_config.server_token = pandoc.utils.stringify(config["server-token"] or "")
  thebe_config.kernel_name = pandoc.utils.stringify(config["kernel-name"] or "python3")
  thebe_config.activate = pandoc.utils.stringify(config["activate"] or "button")
  thebe_config.codemirror_theme = pandoc.utils.stringify(config["codemirror-theme"] or "default")

  -- Derive ws-url from server-url if not explicitly set
  if config["ws-url"] then
    thebe_config.ws_url = pandoc.utils.stringify(config["ws-url"])
  else
    thebe_config.ws_url = thebe_config.server_url:gsub("^http", "ws")
  end
end

function CodeBlock(block)
  if not quarto.doc.is_format("html") then
    return
  end

  -- Only transform Python blocks
  if not block.classes:includes("python") then
    return
  end

  block.attributes["data-thebe-executable"] = "true"
  block.attributes["data-language"] = "python"
  has_python_blocks = true

  return block
end

function Pandoc(doc)
  if not quarto.doc.is_format("html") then
    return
  end

  if not has_python_blocks then
    return
  end

  -- Inject Thebe config and CDN script into header
  local header_html = string.format([[
<script type="text/x-thebe-config">
{
  requestKernel: true,
  useBinder: false,
  useJupyterLite: false,
  kernelOptions: {
    name: "%s",
    serverSettings: {
      "baseUrl": "%s",
      "token": "%s",
      "wsUrl": "%s"
    }
  },
  codeMirrorConfig: {
    theme: "%s"
  },
  selector: "[data-thebe-executable]",
  predefinedOutput: true
}
</script>
<link rel="stylesheet" href="https://unpkg.com/thebe@0.9.3/lib/thebe/thebe.css" />
<script src="https://unpkg.com/thebe@0.9.3/lib/index.js"></script>
]], thebe_config.kernel_name,
    thebe_config.server_url,
    thebe_config.server_token,
    thebe_config.ws_url,
    thebe_config.codemirror_theme)

  quarto.doc.include_text("in-header", header_html)

  -- Inject runtime config as a global variable (after body so DOM is ready)
  local config_js = string.format([[
<script>
window.quartoThebeConfig = {
  activate: "%s",
  serverUrl: "%s",
  serverToken: "%s",
  wsUrl: "%s",
  kernelName: "%s"
};
</script>
]], thebe_config.activate,
    thebe_config.server_url,
    thebe_config.server_token,
    thebe_config.ws_url,
    thebe_config.kernel_name)

  quarto.doc.include_text("after-body", config_js)

  -- Inject override styles after body so they load last and win
  quarto.doc.include_text("after-body", [[
<style>
/* quarto-thebe overrides — injected last to win specificity battles */
.thebe-cell { font-size: 18px !important; text-align: left !important; margin: 0.5em 0 !important; }
.thebe-cell .thebe-controls { display: none !important; }
.thebe-cell .CodeMirror { height: auto; max-height: 400px; border: 1px solid #ddd; border-radius: 4px; background: #f8f8f8; }
/* Line number gutter */
.thebe-cell .CodeMirror-gutters { min-width: 40px !important; }
.thebe-cell .CodeMirror-linenumber { min-width: 32px !important; padding: 0 8px 0 4px !important; }
.thebe-cell .CodeMirror pre.CodeMirror-line,
.thebe-cell .CodeMirror pre.CodeMirror-line-like { padding-left: 8px !important; }
/* Output area */
.thebe-cell .thebe-output,
.thebe-cell .jp-OutputArea { max-height: 300px; overflow-y: auto; text-align: left !important; margin-top: 12px !important; }
.thebe-cell .jp-OutputArea pre { font-size: inherit !important; }
.thebe-cell .jp-RenderedHTML { text-align: left !important; }
</style>
]])

  -- Add our runtime JS as an HTML dependency
  quarto.doc.add_html_dependency({
    name = "quarto-thebe",
    version = "0.1.0",
    scripts = {"quarto-thebe.js"}
  })
end

return {
  {Meta = Meta},
  {CodeBlock = CodeBlock},
  {Pandoc = Pandoc}
}
