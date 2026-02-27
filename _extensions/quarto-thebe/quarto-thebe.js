// quarto-thebe.js: Runtime logic for the quarto-thebe extension
(function () {
  "use strict";

  function init() {
    var config = window.quartoThebeConfig || {};
    var mode = config.activate || "button";

    if (mode === "auto") {
      bootstrapThebe();
    } else if (mode === "button") {
      createActivateButton();
    }
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }

  function createActivateButton() {
    var btn = document.createElement("button");
    btn.id = "thebe-activate-btn";
    btn.textContent = "Connect Kernel";
    btn.style.cssText =
      "position:fixed;bottom:16px;right:16px;z-index:9999;" +
      "padding:8px 16px;border-radius:4px;border:1px solid #ccc;" +
      "background:#f8f8f8;cursor:pointer;font-size:14px;" +
      "font-family:system-ui,sans-serif;";
    btn.addEventListener("click", function () {
      bootstrapThebe();
    });
    document.body.appendChild(btn);
  }

  function getThebeLib() {
    if (typeof thebelab !== "undefined") return thebelab;
    if (typeof thebe !== "undefined") return thebe;
    return null;
  }

  function refreshAllEditors() {
    // Refresh all CodeMirror instances so cursor aligns with font-size
    function doRefresh() {
      document.querySelectorAll(".CodeMirror").forEach(function (el) {
        if (el.CodeMirror) {
          el.CodeMirror.refresh();
        }
      });
    }
    // Multiple refreshes at different timings to catch layout settling
    setTimeout(doRefresh, 100);
    setTimeout(doRefresh, 500);
    setTimeout(doRefresh, 1500);

    // Refresh on slide change (editors on other slides need it)
    if (typeof Reveal !== "undefined") {
      Reveal.on("slidechanged", function () {
        setTimeout(doRefresh, 100);
      });
    }

    // Refresh when any editor gets focus (catches remaining issues)
    document.addEventListener("focusin", function (e) {
      var cm = e.target.closest && e.target.closest(".CodeMirror");
      if (cm && cm.CodeMirror) {
        cm.CodeMirror.refresh();
      }
    });
  }

  function updateButton(text, state) {
    var btn = document.getElementById("thebe-activate-btn");
    if (!btn) return;
    btn.textContent = text;
    if (state === "connecting") {
      btn.disabled = true;
      btn.style.background = "#fff3cd";
      btn.style.borderColor = "#ffc107";
    } else if (state === "connected") {
      btn.disabled = true;
      btn.style.background = "#d4edda";
      btn.style.borderColor = "#28a745";
    } else if (state === "error") {
      btn.disabled = false;
      btn.style.background = "#f8d7da";
      btn.style.borderColor = "#dc3545";
    }
  }

  function bootstrapThebe() {
    updateButton("Connecting...", "connecting");

    var lib = getThebeLib();
    if (!lib) {
      updateButton("Error: Thebe not loaded", "error");
      return;
    }

    var config = window.quartoThebeConfig || {};
    var serverSettings = {
      baseUrl: config.serverUrl || "http://localhost:8888",
      token: config.serverToken || "",
      wsUrl: config.wsUrl || "",
      appendToken: true
    };

    lib.bootstrap({
      useBinder: false,
      useJupyterLite: false,
      requestKernel: true,
      selector: "[data-thebe-executable]",
      serverSettings: serverSettings,
      mountRunButton: false,
      mountRunAllButton: false,
      mountRestartButton: false,
      mountRestartAllButton: false,
      // Use browser-native cursor to fix alignment in CSS-transformed containers
      codeMirrorConfig: {
        inputStyle: "contenteditable"
      },
      kernelOptions: {
        name: config.kernelName || "python3",
        kernelName: config.kernelName || "python3",
        path: "/",
        serverSettings: serverSettings
      }
    }).then(function (res) {
      console.log("quarto-thebe: bootstrap complete", res);
      updateButton("Kernel Connected", "connected");
      refreshAllEditors();
    }).catch(function (err) {
      console.error("quarto-thebe: bootstrap failed:", err);
      updateButton("Failed: " + (err.message || err), "error");
    });
  }
})();
