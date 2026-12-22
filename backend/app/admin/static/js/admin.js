/* FarmMate AI Administration - progressive enhancement only. */
(function () {
  "use strict";

  var shell = document.getElementById("appShell");
  var toggle = document.getElementById("sidebarToggle");
  var mobileQuery = window.matchMedia("(max-width: 900px)");
  var STORAGE_KEY = "farmmate-admin-sidebar";

  function isMobile() {
    return mobileQuery.matches;
  }

  function syncToggle() {
    if (!toggle || !shell) return;
    var expanded = isMobile()
      ? shell.classList.contains("sidebar-open")
      : !shell.classList.contains("sidebar-collapsed");
    toggle.setAttribute("aria-expanded", expanded ? "true" : "false");
  }

  if (shell && toggle) {
    if (!isMobile() && window.localStorage.getItem(STORAGE_KEY) === "collapsed") {
      shell.classList.add("sidebar-collapsed");
    }
    syncToggle();

    toggle.addEventListener("click", function () {
      if (isMobile()) {
        shell.classList.toggle("sidebar-open");
      } else {
        shell.classList.toggle("sidebar-collapsed");
        window.localStorage.setItem(
          STORAGE_KEY,
          shell.classList.contains("sidebar-collapsed") ? "collapsed" : "expanded"
        );
      }
      syncToggle();
    });

    document.addEventListener("click", function (event) {
      if (
        isMobile() &&
        shell.classList.contains("sidebar-open") &&
        !shell.querySelector(".sidebar").contains(event.target) &&
        !toggle.contains(event.target)
      ) {
        shell.classList.remove("sidebar-open");
        syncToggle();
      }
    });

    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && shell.classList.contains("sidebar-open")) {
        shell.classList.remove("sidebar-open");
        syncToggle();
      }
    });

    mobileQuery.addEventListener("change", function () {
      shell.classList.remove("sidebar-open");
      syncToggle();
    });
  }

  /* Confirmation dialogs for sensitive actions. */
  document.querySelectorAll("form[data-confirm]").forEach(function (form) {
    form.addEventListener("submit", function (event) {
      var message = form.getAttribute("data-confirm");
      if (message && !window.confirm(message)) {
        event.preventDefault();
      }
    });
  });

  /* Prevent double submits once a form is accepted. */
  document.querySelectorAll("form").forEach(function (form) {
    form.addEventListener("submit", function (event) {
      if (event.defaultPrevented) return;
      var submitter = event.submitter;
      if (submitter && submitter.tagName === "BUTTON") {
        window.setTimeout(function () {
          submitter.disabled = true;
        }, 0);
      }
    });
  });
})();
