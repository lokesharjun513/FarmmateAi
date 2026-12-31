/* AI Playground: synthetic tests through the real gateway.
   All model output is rendered with textContent only (never innerHTML). */
(function () {
  "use strict";
  var root = document.getElementById("playground");
  if (!root) return;
  var csrf = root.dataset.csrf;
  var combo = root.dataset.combo;
  var modelSelect = document.getElementById("pgModel");
  var languageSelect = document.getElementById("pgLanguage");
  var modelMeta = document.getElementById("pgModelMeta");
  var log = document.getElementById("pgLog");
  var empty = document.getElementById("pgEmpty");
  var form = document.getElementById("playgroundForm");
  var input = document.getElementById("pgInput");
  var sendBtn = document.getElementById("pgSend");
  var stopBtn = document.getElementById("pgStop");
  var regenBtn = document.getElementById("pgRegen");
  var systemInput = document.getElementById("pgSystem");
  var tempInput = document.getElementById("pgTemp");
  var tokensInput = document.getElementById("pgMaxTokens");
  var inspectorFields = document.getElementById("pgInspectorFields");
  var attemptsList = document.getElementById("pgAttempts");
  var jsonViewer = document.getElementById("pgJson");
  var historyBody = document.getElementById("pgHistoryBody");
  var statsBadge = document.getElementById("pgStats");

  var messages = [];
  var controller = null;
  var generating = false;
  var lastInspector = null;

  function fmt(value, suffix) {
    if (value === null || value === undefined || value === "") return "Unknown";
    if (typeof value === "number") return String(value) + (suffix || "");
    return String(value);
  }

  function showModelMeta() {
    var opt = modelSelect.options[modelSelect.selectedIndex];
    if (!opt) return;
    var parts = [
      "Capability: " + (opt.dataset.capability || "Unknown"),
      "Pricing: " + (opt.dataset.pricing || "Unknown"),
      "Availability: " + (opt.dataset.availability || "Unknown"),
      "Eligibility: " + (opt.dataset.eligibility || "Unknown"),
    ];
    if (opt.dataset.exclude) parts.push("Excluded: " + opt.dataset.exclude);
    if (opt.dataset.reasons) parts.push("Not executable — " + opt.dataset.reasons);
    modelMeta.textContent = parts.join(" · ");
  }

  function addMessage(role, text, kind) {
    if (empty) empty.remove();
    var div = document.createElement("div");
    div.className = "pg-msg pg-msg-" + (kind || role);
    div.textContent = text;
    if (role === "assistant" && !kind) {
      var copyBtn = document.createElement("button");
      copyBtn.type = "button";
      copyBtn.className = "btn btn-ghost pg-copy";
      copyBtn.textContent = "Copy response";
      copyBtn.addEventListener("click", function () {
        var done = function () { copyBtn.textContent = "Copied"; };
        if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(text).then(done, done);
        } else { done(); }
      });
      div.appendChild(document.createElement("br"));
      div.appendChild(copyBtn);
    }
    log.appendChild(div);
    log.scrollTop = log.scrollHeight;
    return div;
  }

  function renderInspector(inspector) {
    lastInspector = inspector;
    var fields = inspectorFields.querySelectorAll("[data-field]");
    fields.forEach(function (dd) {
      var key = dd.dataset.field;
      var value = inspector[key];
      if (key === "total_latency_ms") dd.textContent = fmt(value, " ms");
      else if (key === "time_to_first_token_ms" && value === null)
        dd.textContent = "Unknown (non-streaming gateway)";
      else dd.textContent = fmt(value);
    });
    attemptsList.textContent = "";
    var attempts = inspector.attempt_history || [];
    if (!attempts.length) {
      var li = document.createElement("li");
      li.textContent = "Unknown";
      attemptsList.appendChild(li);
    } else {
      attempts.forEach(function (a) {
        var li = document.createElement("li");
        li.textContent =
          "Attempt " + fmt(a.attempt_number) + ": " + fmt(a.provider_name) +
          " · requested " + fmt(a.requested_model) +
          " · provider-reported " + fmt(a.returned_model) +
          " · HTTP " + fmt(a.http_status) +
          (a.error_category ? " · " + a.error_category : " · success") +
          " · " + fmt(a.provider_duration_ms, " ms");
        attemptsList.appendChild(li);
      });
    }
    jsonViewer.textContent = JSON.stringify(inspector, null, 2);
  }

  function prependHistory(inspector) {
    var row = document.createElement("tr");
    [inspector.request_timestamp, inspector.requested_model,
     inspector.selected_provider, inspector.actual_resolved_model_id,
     inspector.error_category ? "failed · " + inspector.error_category : "succeeded",
     fmt(inspector.total_latency_ms, " ms"),
     String((inspector.attempt_history || []).length)
    ].forEach(function (cell) {
      var td = document.createElement("td");
      td.textContent = typeof cell === "string" ? cell : fmt(cell);
      row.appendChild(td);
    });
    var placeholder = historyBody.querySelector("td[colspan]");
    if (placeholder) placeholder.parentElement.remove();
    historyBody.prepend(row);
    var total = (parseInt(statsBadge.dataset.total || "0", 10) || 0) + 1;
    var succeeded = parseInt(statsBadge.dataset.succeeded || "0", 10) || 0;
    var failed = parseInt(statsBadge.dataset.failed || "0", 10) || 0;
    if (inspector.error_category) failed += 1; else succeeded += 1;
    statsBadge.dataset.total = String(total);
    statsBadge.dataset.succeeded = String(succeeded);
    statsBadge.dataset.failed = String(failed);
    statsBadge.textContent = total + " total · " + succeeded + " succeeded · " + failed + " failed";
  }

  function setGenerating(on) {
    generating = on;
    sendBtn.disabled = on || input.disabled;
    stopBtn.hidden = !on;
    regenBtn.disabled = on || !messages.some(function (m) { return m.role === "user"; });
  }

  async function send(reuseLastUser) {
    if (generating) return;
    var text = input.value.trim();
    if (!reuseLastUser) {
      if (!text) return;
      messages.push({ role: "user", content: text });
      addMessage("user", text);
      input.value = "";
    } else {
      while (messages.length && messages[messages.length - 1].role === "assistant") {
        messages.pop();
      }
      if (!messages.length) return;
    }
    setGenerating(true);
    var thinking = addMessage("assistant", "Generating…", "system");
    controller = new AbortController();

    var data = new FormData();
    data.append("csrf_token", csrf);
    data.append("model", modelSelect.value);
    data.append("language", languageSelect.value);
    data.append("system_prompt", systemInput.value || "");
    data.append("temperature", tempInput.value || "");
    data.append("max_tokens", tokensInput.value || "");
    data.append("messages_json", JSON.stringify(messages));

    try {
      var resp = await fetch((root.dataset.basePath || "/admin") + "/ai-playground/chat/stream", {
        method: "POST",
        body: data,
        signal: controller.signal,
        credentials: "same-origin",
      });
      if (!resp.ok && !resp.body) throw new Error("http_" + resp.status);
      var reader = resp.body.getReader();
      var decoder = new TextDecoder();
      var buffer = "";
      var resultPayload = null;
      for (;;) {
        var chunk = await reader.read();
        if (chunk.done) break;
        buffer += decoder.decode(chunk.value, { stream: true });
        var sep;
        while ((sep = buffer.indexOf("\n\n")) >= 0) {
          var rawEvent = buffer.slice(0, sep);
          buffer = buffer.slice(sep + 2);
          var lines = rawEvent.split("\n");
          var eventName = "";
          var payload = "";
          lines.forEach(function (line) {
            if (line.indexOf("event:") === 0) eventName = line.slice(6).trim();
            if (line.indexOf("data:") === 0) payload += line.slice(5).trim();
          });
          if (!payload) continue;
          var parsed;
          try { parsed = JSON.parse(payload); } catch (e) { continue; }
          if (eventName === "result") resultPayload = parsed;
          else if (eventName === "cancelled") resultPayload = { cancelled: true };
        }
      }
      thinking.remove();
      if (!resultPayload) {
        addMessage("assistant", "No response received from the gateway.", "error");
      } else if (resultPayload.cancelled) {
        addMessage("assistant", "Generation stopped.", "system");
      } else if (resultPayload.assistant_text) {
        messages.push({ role: "assistant", content: resultPayload.assistant_text });
        addMessage("assistant", resultPayload.assistant_text);
      } else if (resultPayload.error) {
        var msg = resultPayload.error.message || "Request failed.";
        if (resultPayload.error.recovery_steps && resultPayload.error.recovery_steps.length) {
          msg += "\n\nTo recover:\n" + resultPayload.error.recovery_steps.map(function (s) { return "• " + s; }).join("\n");
        }
        addMessage("assistant", msg, "error");
        // Keep the failed user turn as the last user message (no assistant
        // turn recorded) so Regenerate retries the same prompt.
      }
      if (resultPayload && resultPayload.inspector) {
        renderInspector(resultPayload.inspector);
        prependHistory(resultPayload.inspector);
      }
    } catch (err) {
      thinking.remove();
      if (err && err.name === "AbortError") {
        addMessage("assistant", "Generation stopped.", "system");
      } else {
        addMessage("assistant", "Request failed. See the inspector for details.", "error");
      }
    } finally {
      setGenerating(false);
      controller = null;
      input.focus();
    }
  }

  form.addEventListener("submit", function (ev) {
    ev.preventDefault();
    send(false);
  });
  input.addEventListener("keydown", function (ev) {
    if (ev.key === "Enter" && !ev.shiftKey) {
      ev.preventDefault();
      send(false);
    }
  });
  stopBtn.addEventListener("click", function () {
    if (controller) controller.abort();
  });
  document.getElementById("pgRegen").addEventListener("click", function () {
    send(true);
  });
  function clearChat() {
    if (generating && controller) controller.abort();
    messages = [];
    log.textContent = "";
    var note = document.createElement("div");
    note.className = "pg-msg-system";
    note.textContent = "Conversation cleared.";
    log.appendChild(note);
    setGenerating(false);
    regenBtn.disabled = true;
    input.focus();
  }
  document.getElementById("pgClear").addEventListener("click", clearChat);
  document.getElementById("pgNew").addEventListener("click", clearChat);
  modelSelect.addEventListener("change", showModelMeta);
  showModelMeta();
})();
