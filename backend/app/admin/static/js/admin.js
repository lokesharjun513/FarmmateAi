/* FarmMate AI Administration — progressive enhancement only.
   All forms remain functional without JavaScript; no external dependencies. */
(function () {
  "use strict";

  var shell = document.getElementById("appShell");
  var toggle = document.getElementById("sidebarToggle");
  var sidebar = document.getElementById("sidebar");
  var mobileQuery = window.matchMedia("(max-width: 900px)");
  var SIDEBAR_KEY = "farmmate-admin-sidebar";
  var THEME_KEY = "farmmate-admin-theme";

  function setExpanded(expanded) {
    if (!shell || !toggle) return;
    shell.classList.toggle("sidebar-collapsed", !expanded && !mobileQuery.matches);
    shell.classList.toggle("sidebar-open", expanded && mobileQuery.matches);
    toggle.setAttribute("aria-expanded", String(expanded));
  }

  function syncInitialState() {
    if (!shell || !toggle) return;
    var stored = null;
    try { stored = localStorage.getItem(SIDEBAR_KEY); } catch (_) {}
    var expanded = stored === null ? true : stored === "expanded";
    if (mobileQuery.matches) {
      shell.classList.remove("sidebar-collapsed", "sidebar-open");
      toggle.setAttribute("aria-expanded", "false");
    } else {
      setExpanded(expanded);
    }
  }

  function closeMobile() {
    if (shell) shell.classList.remove("sidebar-open");
    if (toggle) toggle.setAttribute("aria-expanded", "false");
  }

  if (toggle) {
    syncInitialState();
    toggle.addEventListener("click", function () {
      var expanded = toggle.getAttribute("aria-expanded") !== "true";
      setExpanded(expanded);
      try { localStorage.setItem(SIDEBAR_KEY, expanded ? "expanded" : "collapsed"); } catch (_) {}
    });
    var backdrop = document.createElement("button");
    backdrop.type = "button";
    backdrop.className = "sidebar-backdrop";
    backdrop.setAttribute("aria-label", "Close navigation");
    backdrop.addEventListener("click", closeMobile);
    shell.appendChild(backdrop);
    document.addEventListener("click", function (event) {
      if (!shell.classList.contains("sidebar-open")) return;
      if (sidebar && sidebar.contains(event.target)) return;
      if (shell.contains(event.target)) return;
      closeMobile();
    });
    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape") closeMobile();
    });
    mobileQuery.addEventListener("change", function () {
      closeMobile();
      if (!mobileQuery.matches) setExpanded(true);
    });
  }

  /* Appearance: Light / Dark / System (persists across pages and auth) */
  function applyTheme(mode) {
    var root = document.documentElement;
    if (mode === "light" || mode === "dark") root.setAttribute("data-theme", mode);
    else root.removeAttribute("data-theme");
    document.querySelectorAll(".theme-option").forEach(function (btn) {
      btn.setAttribute("aria-pressed", String(btn.dataset.theme === mode));
    });
  }
  var savedMode = "system";
  try { savedMode = localStorage.getItem(THEME_KEY) || "system"; } catch (_) {}
  applyTheme(savedMode);
  document.querySelectorAll(".theme-option").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var mode = btn.dataset.theme;
      applyTheme(mode);
      try { localStorage.setItem(THEME_KEY, mode); } catch (_) {}
      var menu = document.getElementById("accountMenu");
      if (menu && !menu.hidden) {
        menu.hidden = true;
        menuToggle.setAttribute("aria-expanded", "false");
        menuToggle.focus();
      }
    });
  });
  window.addEventListener("storage", function (event) {
    if (event.key === THEME_KEY) applyTheme(event.newValue || "system");
  });

  /* Compact mobile account/appearance menu */
  var menuToggle = document.getElementById("accountMenuToggle");
  var accountMenu = document.getElementById("accountMenu");
  if (menuToggle && accountMenu) {
    function closeMenu() {
      accountMenu.hidden = true;
      menuToggle.setAttribute("aria-expanded", "false");
    }
    menuToggle.addEventListener("click", function () {
      var open = accountMenu.hidden;
      accountMenu.hidden = !open;
      menuToggle.setAttribute("aria-expanded", String(open));
    });
    document.addEventListener("click", function (event) {
      if (!accountMenu.hidden && !accountMenu.contains(event.target) && !menuToggle.contains(event.target)) closeMenu();
    });
    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && !accountMenu.hidden) {
        closeMenu();
        menuToggle.focus();
      }
    });
  }

  /* Password visibility toggle */
  document.querySelectorAll("[data-password-toggle]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var input = btn.parentElement.querySelector("input");
      if (!input) return;
      var show = input.type === "password";
      input.type = show ? "text" : "password";
      btn.textContent = show ? "Hide" : "Show";
      btn.setAttribute("aria-label", show ? "Hide password" : "Show password");
      btn.setAttribute("aria-pressed", String(show));
    });
  });

  /* Dismissible, time-bounded notices (fixed server text only) */
  document.querySelectorAll(".notice").forEach(function (notice) {
    if (notice.querySelector(".notice-dismiss")) return;
    var btn = document.createElement("button");
    btn.type = "button";
    btn.className = "notice-dismiss";
    btn.setAttribute("aria-label", "Dismiss notification");
    btn.textContent = "×";
    btn.addEventListener("click", function () { notice.remove(); });
    notice.appendChild(btn);
    window.setTimeout(function () {
      if (notice.isConnected) notice.remove();
    }, 8000);
  });

  /* Accessible confirmation dialog for form[data-confirm] */
  var confirmDialog = document.createElement("dialog");
  confirmDialog.className = "premium-dialog";
  confirmDialog.setAttribute("aria-labelledby", "confirmTitle");
  confirmDialog.innerHTML =
    '<div class="dialog-head"><h2 id="confirmTitle">Confirm action</h2>' +
    '<button type="button" class="icon-button" data-dialog-close aria-label="Close">×</button></div>' +
    '<div class="dialog-body"><p data-confirm-text></p></div>' +
    '<div class="dialog-foot"><button type="button" class="btn btn-ghost" data-dialog-close>Cancel</button>' +
    '<button type="button" class="btn btn-danger" data-dialog-confirm>Confirm</button></div>';
  document.body.appendChild(confirmDialog);
  var pendingForm = null;
  confirmDialog.querySelectorAll("[data-dialog-close]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      pendingForm = null;
      confirmDialog.close();
    });
  });
  confirmDialog.querySelector("[data-dialog-confirm]").addEventListener("click", function () {
    var form = pendingForm;
    pendingForm = null;
    confirmDialog.close();
    if (form) {
      form.dataset.confirmed = "true";
      form.requestSubmit();
      delete form.dataset.confirmed;
    }
  });

  document.querySelectorAll("form[data-confirm]").forEach(function (form) {
    form.addEventListener("submit", function (event) {
      if (form.dataset.submitting === "true") {
        event.preventDefault();
        return;
      }
      if (form.dataset.confirmed === "true") return;
      event.preventDefault();
      var text = confirmDialog.querySelector("[data-confirm-text]");
      text.textContent = form.getAttribute("data-confirm") || "Continue with this action?";
      pendingForm = form;
      lastDialogTrigger = form.querySelector("button[type='submit'], button:not([type])");
      if (typeof confirmDialog.showModal === "function") confirmDialog.showModal();
      else if (window.confirm(text.textContent)) {
        form.dataset.confirmed = "true";
        form.requestSubmit();
        delete form.dataset.confirmed;
      }
    });
  });

  /* Modal focus trap, Escape handling and focus restoration */
  var lastDialogTrigger = null;
  document.querySelectorAll("dialog.premium-dialog").forEach(function (dialog) {
    dialog.addEventListener("close", function () {
      pendingForm = null;
      if (lastDialogTrigger && lastDialogTrigger.isConnected) lastDialogTrigger.focus();
      lastDialogTrigger = null;
    });
    dialog.addEventListener("keydown", function (event) {
      if (event.key !== "Tab") return;
      var focusable = Array.prototype.slice.call(
        dialog.querySelectorAll("button:not([disabled]), a[href], input:not([disabled]), select:not([disabled]), [tabindex]:not([tabindex='-1'])")
      ).filter(function (el) { return el.offsetParent !== null; });
      if (!focusable.length) return;
      var first = focusable[0];
      var last = focusable[focusable.length - 1];
      if (event.shiftKey && document.activeElement === first) {
        event.preventDefault(); last.focus();
      } else if (!event.shiftKey && document.activeElement === last) {
        event.preventDefault(); first.focus();
      }
    });
  });

  /* Provider details drawer */
  var providerDialog = document.getElementById("providerDialog");
  if (providerDialog && typeof providerDialog.showModal === "function") {
    document.querySelectorAll("[data-manage-provider]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        lastDialogTrigger = btn;
        var card = btn.closest("[data-provider-card]");
        if (!card) return;
        var d = card.dataset;
        providerDialog.querySelector("[data-field='name']").textContent = d.providerName || "—";
        providerDialog.querySelector("[data-field='host']").textContent = d.providerHost || "—";
        providerDialog.querySelector("[data-field='credentials']").textContent =
          d.credentialStatus || "unconfigured";
        providerDialog.querySelector("[data-field='approval']").textContent =
          (d.approved === "true" ? "Approved" : "Not approved") +
          " · " + (d.freeVerified === "true" ? "Free-tier verified" : "Free-tier unverified");
        providerDialog.querySelector("[data-field='health']").textContent =
          (d.health || "UNKNOWN") + " · Discovery " + (d.discovery || "PENDING");
        providerDialog.querySelector("[data-field='quota']").textContent = d.quota || "Unknown";
        providerDialog.querySelector("[data-field='explanation']").textContent =
          d.explanation || "No provider diagnostics available.";
        var formId = d.approvalForm;
        var actionBtn = providerDialog.querySelector("[data-submit-form]");
        actionBtn.textContent = "Open approval controls";
        actionBtn.onclick = function () {
          providerDialog.close();
          var target = formId && document.getElementById(formId);
          if (target) {
            target.scrollIntoView({ behavior: "smooth", block: "center" });
            var first = target.querySelector("input[type='checkbox'], button");
            if (first) first.focus();
          }
        };
        providerDialog.showModal();
      });
    });
    providerDialog.querySelectorAll("[data-dialog-close]").forEach(function (btn) {
      btn.addEventListener("click", function () { providerDialog.close(); });
    });
  }

  /* Client-side inventory filtering & pagination (progressive enhancement) */
  document.querySelectorAll("[data-filter-table]").forEach(function (bar) {
    var table = document.getElementById(bar.dataset.filterTable);
    if (!table) return;
    var rows = Array.prototype.slice.call(table.querySelectorAll("tbody tr"));
    var controls = {};
    bar.querySelectorAll("[data-filter]").forEach(function (el) {
      controls[el.dataset.filter] = el;
      el.addEventListener("input", render);
      el.addEventListener("change", render);
    });
    var size = parseInt(table.dataset.pageSize || "10", 10);
    var pager = document.querySelector('[data-pagination="' + table.id + '"]');
    var page = 1;

    function matches(row) {
      if (controls.search && controls.search.value.trim()) {
        var q = controls.search.value.trim().toLowerCase();
        if ((row.dataset.search || "").indexOf(q) === -1) return false;
      }
      return ["provider", "availability", "eligibility", "benchmark"].every(function (key) {
        var control = controls[key];
        return !control || !control.value || row.dataset[key] === control.value;
      });
    }

    function render() {
      var visible = rows.filter(matches);
      var pages = Math.max(1, Math.ceil(visible.length / size));
      if (page > pages) page = pages;
      var start = (page - 1) * size;
      rows.forEach(function (row) { row.hidden = true; });
      visible.slice(start, start + size).forEach(function (row) { row.hidden = false; });
      if (pager) {
        var info = pager.querySelector("[data-page-info]");
        var links = pager.querySelector("[data-page-links]");
        pager.hidden = visible.length <= size;
        if (info) {
          info.textContent = visible.length
            ? "Showing " + (start + 1) + "–" + Math.min(start + size, visible.length) + " of " + visible.length
            : "No matching models";
        }
        if (links) {
          links.textContent = "";
          for (var i = 1; i <= pages; i++) {
            var btn = document.createElement("button");
            btn.type = "button";
            btn.className = "page-link" + (i === page ? " is-current" : "");
            btn.textContent = String(i);
            btn.setAttribute("aria-label", "Page " + i);
            (function (target) {
              btn.addEventListener("click", function () { page = target; render(); });
            })(i);
            links.appendChild(btn);
          }
        }
      }
    }
    render();
  });

  /* Pagination footer page-size navigation */
  document.querySelectorAll("[data-page-size-nav]").forEach(function (select) {
    select.addEventListener("change", function () {
      if (select.value) window.location.assign(select.value);
    });
  });

  /* Auto-submit filter selects, double-submit protection, loading states */
  document.querySelectorAll("select.auto-submit").forEach(function (select) {
    select.addEventListener("change", function () { select.form.requestSubmit(); });
  });
  document.querySelectorAll("form[method='post']").forEach(function (form) {
    form.addEventListener("submit", function (event) {
      if (event.defaultPrevented) return;
      if (form.dataset.submitting === "true") {
        event.preventDefault();
        return;
      }
      form.dataset.submitting = "true";
      var button = form.querySelector("button[type='submit'], button:not([type])");
      if (button && !button.disabled) {
        button.classList.add("is-loading");
        button.setAttribute("aria-disabled", "true");
      }
    });
  });
  window.addEventListener("pageshow", function () {
    document.querySelectorAll("form[data-submitting]").forEach(function (form) {
      delete form.dataset.submitting;
      var button = form.querySelector(".is-loading");
      if (button) {
        button.classList.remove("is-loading");
        button.removeAttribute("aria-disabled");
      }
    });
  });
})();
