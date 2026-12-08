document.addEventListener("DOMContentLoaded", function () {
  document.querySelectorAll("[data-lb-reason-form]").forEach(function (form) {
    var reason = form.querySelector("[data-lb-reason]");
    var submit = form.querySelector("[data-lb-submit]");
    if (!reason || !submit) { return; }
    var minimum = parseInt(reason.getAttribute("minlength"), 10) || 0;
    var sync = function () { submit.disabled = reason.value.trim().length < minimum; };
    reason.addEventListener("input", sync);
    reason.addEventListener("blur", sync);
    sync();
  });
});

function lbBindActionForms(root) {
  root.querySelectorAll("[data-lb-action-form]").forEach(function (form) {
    var reason = form.querySelector("[data-lb-reason]");
    var submits = form.querySelectorAll("[data-lb-submit]");
    var confirmation = form.querySelector("[data-lb-confirmation]");
    if (submits.length === 0 || (!reason && !confirmation)) { return; }
    var minimum = reason ? parseInt(reason.getAttribute("minlength"), 10) || 0 : 0;
    var expected = form.getAttribute("data-lb-expected");
    var sync = function () {
      var ok = !reason || reason.value.trim().length >= minimum;
      if (confirmation) { ok = ok && confirmation.value === expected; }
      submits.forEach(function (submit) { submit.disabled = !ok; });
    };
    if (reason) { reason.addEventListener("input", sync); }
    if (confirmation) { confirmation.addEventListener("input", sync); }
    sync();
  });
}

document.addEventListener("DOMContentLoaded", function () { lbBindActionForms(document); });

function lbBindConfirmDialogs(root) {
  root.querySelectorAll("[data-lb-confirm-dialog]").forEach(function (dialog) {
    var form = dialog.closest("form");
    var submit = dialog.querySelector("[data-lb-submit]");
    var fields = dialog.querySelectorAll("[data-lb-reason], [data-lb-confirmation]");
    var cancel = dialog.querySelector("[data-lb-confirm-cancel]");
    var phased = !!dialog.closest(".lb-action-dialog");
    var opened = null;
    var behind = function () { return form.querySelectorAll(":scope > :not(dialog)"); };
    var dismiss = function () {
      if (!phased || !dialog.open || window.matchMedia("(prefers-reduced-motion: reduce)").matches) { dialog.close(); return; }
      dialog.classList.add("lb-leaving");
      dialog.addEventListener("animationend", function () {
        dialog.classList.remove("lb-leaving");
        dialog.close();
      }, { once: true });
    };
    form.querySelectorAll("[data-lb-confirm-open]").forEach(function (opener) {
      opener.addEventListener("click", function () {
        if (submit) {
          var value = opener.getAttribute("data-lb-submit-value");
          if (value !== null) { submit.value = value; submit.textContent = opener.textContent; }
        }
        opened = opener;
        if (phased) {
          behind().forEach(function (node) { node.inert = true; });
          form.setAttribute("data-lb-phase", "confirm");
          dialog.show();
        } else {
          dialog.showModal();
        }
        if (fields.length > 0) { fields[0].focus(); }
      });
    });
    if (phased) {
      dialog.addEventListener("keydown", function (event) {
        if (event.key !== "Escape") { return; }
        event.preventDefault();
        event.stopPropagation();
        dismiss();
      });
    }
    fields.forEach(function (field) {
      field.addEventListener("keydown", function (event) {
        if (event.key !== "Enter") { return; }
        event.preventDefault();
        if (submit && !submit.disabled) { submit.click(); }
      });
    });
    if (cancel) { cancel.addEventListener("click", dismiss); }
    dialog.addEventListener("click", function (event) { if (event.target === dialog) { dismiss(); } });
    dialog.addEventListener("close", function () {
      if (phased) {
        form.removeAttribute("data-lb-phase");
        behind().forEach(function (node) { node.inert = false; });
        if (opened) { opened.focus(); }
      }
      fields.forEach(function (field) {
        field.value = "";
        field.dispatchEvent(new Event("input", { bubbles: true }));
      });
    });
  });
}

document.addEventListener("DOMContentLoaded", function () { lbBindConfirmDialogs(document); });

document.addEventListener("DOMContentLoaded", function () {
  var toggle = document.querySelector(".lb-sidebar-toggle");
  if (toggle && window.matchMedia("(min-width: 40.01rem)").matches) { toggle.setAttribute("open", ""); }
});

function lbBindCopy(root) {
  root.querySelectorAll("[data-lb-copy]").forEach(function (button) {
    button.addEventListener("click", function () {
      var input = document.getElementById(button.getAttribute("data-lb-copy"));
      if (!input) { return; }
      input.select();
      if (navigator.clipboard) { navigator.clipboard.writeText(input.value); } else { document.execCommand("copy"); }
      button.textContent = button.getAttribute("data-lb-copied");
    });
  });
}

document.addEventListener("DOMContentLoaded", function () { lbBindCopy(document); });

function lbDirty(root) {
  var fields = root.querySelectorAll("form:not(.lb-reveal-form) input, form:not(.lb-reveal-form) textarea, form:not(.lb-reveal-form) select");
  return Array.prototype.some.call(fields, function (field) {
    if (field.closest(".lb-reveal-form")) { return false; }
    var type = (field.getAttribute("type") || "").toLowerCase();
    if (type === "hidden" || type === "submit" || type === "button") { return false; }
    if (field.tagName === "SELECT") {
      if (field.multiple) {
        return Array.prototype.some.call(field.options, function (option) { return option.selected !== option.defaultSelected; });
      }
      var base = 0;
      for (var i = 0; i < field.options.length; i++) { if (field.options[i].defaultSelected) { base = i; break; } }
      return field.selectedIndex !== base;
    }
    if (type === "checkbox" || type === "radio") { return field.checked !== field.defaultChecked; }
    return field.value !== field.defaultValue;
  });
}

document.addEventListener("DOMContentLoaded", function () {
  document.querySelectorAll("[data-lb-countdown]").forEach(function (eye) {
    var label = eye.querySelector("[data-lb-countdown-label]");
    var form = eye.closest("form");
    var deadline = performance.now() + parseInt(eye.getAttribute("data-lb-remaining"), 10) * 1000;
    var running = eye.getAttribute("data-lb-label-running");
    var timer = null;
    var done = false;
    var pad = function (n) { return n < 10 ? "0" + n : String(n); };
    var tick = function () {
      var left = Math.max(0, Math.ceil((deadline - performance.now()) / 1000));
      label.textContent = running.replace("%{time}", pad(Math.floor(left / 60)) + ":" + pad(left % 60));
      eye.classList.toggle("lb-eye-warn", left <= 60);
      if (left > 0 || done) { return; }
      done = true;
      clearInterval(timer);
      if (!lbDirty(document)) { if (form.requestSubmit) { form.requestSubmit(); } else { form.submit(); } return; }
      document.documentElement.classList.add("lb-expired");
      eye.classList.remove("lb-eye-on", "lb-eye-warn");
      eye.classList.add("lb-eye-expired");
      label.textContent = eye.getAttribute("data-lb-label-expired");
      var end = eye.querySelector(".lb-eye-end");
      if (end) { end.hidden = true; }
    };
    timer = setInterval(tick, 1000);
    document.addEventListener("visibilitychange", function () { if (!document.hidden) { tick(); } });
    tick();
  });
});

function lbBindLockedFields(root) {
  var eye = '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>';
  var eyeSlash = '<path d="M3 3l18 18"/>';
  root.querySelectorAll(".lb-locked-field").forEach(function (box) {
    var button = box.querySelector("[data-lb-unlock-button]");
    if (!button) { return; }
    var template = box.querySelector("template[data-lb-control]");
    var field = box.getAttribute("data-lb-field");
    var label = button.querySelector("[data-lb-label]");
    var icon = button.querySelector("svg");
    var failure = null;

    var conceal = function (on) {
      box.classList.toggle("lb-concealed", on);
      button.setAttribute("aria-pressed", on ? "false" : "true");
      var text = button.getAttribute(on ? "data-lb-show" : "data-lb-hide");
      label.textContent = text;
      button.title = text;
      button.setAttribute("aria-label", text);
      icon.innerHTML = on ? eye : eye + eyeSlash;
    };

    var arm = function (control) {
      icon.innerHTML = eye;
      button.onmousedown = function (event) { event.preventDefault(); };
      button.onclick = function () {
        var hidden = box.classList.contains("lb-concealed");
        conceal(!hidden);
        if (hidden) { control.focus(); }
      };
      control.addEventListener("focus", function () { conceal(false); });
      box.addEventListener("focusout", function (event) {
        if (!box.contains(event.relatedTarget)) { conceal(true); }
      });
    };

    if (box.hasAttribute("data-lb-unlock-open")) {
      arm(box.querySelector("input:not([type=hidden]), textarea, select"));
      conceal(true);
      return;
    }

    var open = function (value) {
      var fragment = template.content.cloneNode(true);
      var control = fragment.querySelector("input, textarea, select");
      if (value !== null && value !== undefined) {
        if (control.type === "checkbox") { control.checked = !!value; } else { control.value = value; }
      }
      box.replaceChild(fragment, box.querySelector("input:disabled"));
      var flag = document.createElement("input");
      flag.type = "hidden"; flag.name = "unlocked[]"; flag.value = field;
      box.appendChild(flag);
      arm(control);
      conceal(false);
      control.focus();
    };

    button.onclick = function () {
      if (failure) { failure.remove(); failure = null; }
      var url = box.getAttribute("data-lb-unlock-url");
      if (!url) { open(""); return; }
      var token = document.querySelector('meta[name="csrf-token"]');
      button.disabled = true;
      fetch(url, { method: "POST", credentials: "same-origin", headers: { "Accept": "application/json", "X-CSRF-Token": token ? token.content : "" } })
        .then(function (response) { if (!response.ok) { throw new Error(response.status); } return response.json(); })
        .then(function (data) { open(data.value); })
        .catch(function () {
          failure = document.createElement("small");
          failure.className = "lb-unlock-failed";
          failure.setAttribute("role", "alert");
          failure.textContent = button.getAttribute("data-lb-failed");
          box.appendChild(failure);
        })
        .finally(function () { button.disabled = false; });
    };
  });
}

document.addEventListener("DOMContentLoaded", function () { lbBindLockedFields(document); });

document.addEventListener("DOMContentLoaded", function () {
  var marker = document.querySelector("[data-lb-refresh]");
  var seconds = marker ? parseInt(marker.getAttribute("data-lb-refresh"), 10) : 0;
  if (!seconds) { return; }
  setInterval(function () {
    if (document.visibilityState === "visible" && !document.querySelector("dialog[open]")) { window.location.reload(); }
  }, seconds * 1000);
});

function lbActionDialog() {
  var dialog = document.querySelector("[data-lb-action-dialog]");
  return dialog && typeof dialog.showModal === "function" ? dialog : null;
}

function lbModalFailure(body, message) {
  var old = body.querySelector("[data-lb-modal-failure]");
  if (old) { old.remove(); }
  var note = document.createElement("p");
  note.className = "lb-flash lb-flash-error";
  note.setAttribute("data-lb-modal-failure", "");
  note.setAttribute("role", "alert");
  note.textContent = message;
  body.insertBefore(note, body.firstChild);
}

function lbModalFetch(url, options) {
  var dialog = lbActionDialog();
  var body = dialog.querySelector("[data-lb-action-dialog-body]");
  var token = document.querySelector('meta[name="csrf-token"]');
  var settings = Object.assign({
    credentials: "same-origin",
    headers: { "X-Lucid-Modal": "1", "Accept": "text/html", "X-CSRF-Token": token ? token.content : "" }
  }, options || {});
  return fetch(url, settings).then(function (response) {
    var location = response.headers.get("X-Lucid-Location");
    if (location) { window.location.assign(location); return; }
    if (response.redirected) { window.location.assign(response.url); return; }
    return response.text().then(function (html) {
      body.innerHTML = html;
      lbBindActionForms(body);
      lbBindCopy(body);
      lbBindLockedFields(body);
      lbBindConfirmDialogs(body);
      if (!dialog.open) { dialog.showModal(); }
      var first = body.querySelector(".lb-modal-scroll [data-lb-reason]") || body.querySelector("[data-lb-confirm-open], [data-lb-submit]:not([disabled])") || body.querySelector("input:not([type=hidden]):not([disabled]), textarea:not([disabled]), select:not([disabled])");
      if (first) { first.focus(); }
    });
  });
}

function lbOpenActionModal(url) {
  lbModalFetch(url).catch(function () { window.location.assign(url); });
}

document.addEventListener("click", function (event) {
  if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) { return; }
  var link = event.target.closest && event.target.closest("a[data-lb-modal]");
  if (!link || !lbActionDialog()) { return; }
  event.preventDefault();
  lbOpenActionModal(link.href);
});

document.addEventListener("DOMContentLoaded", function () {
  var dialog = lbActionDialog();
  if (!dialog) { return; }
  var body = dialog.querySelector("[data-lb-action-dialog-body]");

  dialog.addEventListener("submit", function (event) {
    var form = event.target;
    event.preventDefault();
    var submitter = event.submitter;
    var url = submitter && submitter.hasAttribute("formaction") ? submitter.formAction : form.action;
    var data;
    try {
      data = new FormData(form, submitter);
    } catch (error) {
      data = new FormData(form);
      if (submitter && submitter.name) { data.append(submitter.name, submitter.value); }
    }
    if (submitter) { submitter.disabled = true; }
    lbModalFetch(url, { method: "POST", body: data }).catch(function () {
      if (submitter) { submitter.disabled = false; }
      lbModalFailure(body, dialog.getAttribute("data-lb-failed") || "");
    });
  });

  dialog.addEventListener("click", function (event) {
    var closer = event.target.closest && event.target.closest("[data-lb-modal-close]");
    if (closer) { event.preventDefault(); dialog.close(); return; }
    if (event.target === dialog) { dialog.close(); }
  });

  dialog.addEventListener("cancel", function (event) {
    if (body.querySelector("[data-lb-phase]")) { event.preventDefault(); }
  });

  dialog.addEventListener("close", function () { body.replaceChildren(); });
});

document.addEventListener("DOMContentLoaded", function () {
  document.querySelectorAll("[data-lb-scheme-toggle]").forEach(function (button) {
    button.hidden = false;
    button.addEventListener("click", function () {
      var html = document.documentElement;
      var current = html.getAttribute("data-lb-scheme");
      if (!current) { current = window.matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark"; }
      var next = current === "dark" ? "light" : "dark";
      html.setAttribute("data-lb-scheme", next);
      document.cookie = "lb_theme=" + next + "; path=/; max-age=31536000; SameSite=Lax" + (location.protocol === "https:" ? "; Secure" : "");
    });
  });
});

document.addEventListener("DOMContentLoaded", function () {
  document.querySelectorAll("tr[data-lb-href]").forEach(function (row) {
    var go = function (event) {
      if (event.target.closest("a, button, input, select, textarea, summary, label")) { return; }
      if (String(window.getSelection()).length > 0) { return; }
      if (event.button === 2) { return; }
      var href = row.getAttribute("data-lb-href");
      if (event.metaKey || event.ctrlKey || event.button === 1) { window.open(href, "_blank", "noopener"); return; }
      if (event.button === 0) { window.location.href = href; }
    };
    row.addEventListener("click", go);
    row.addEventListener("auxclick", go);
  });
});

document.addEventListener("DOMContentLoaded", function () {
  document.querySelectorAll("[data-lb-switcher]").forEach(function (switcher) {
    var search = switcher.querySelector("[data-lb-switcher-search]");
    var items = switcher.querySelectorAll("[data-lb-switcher-list] li");
    var empty = switcher.querySelector("[data-lb-switcher-empty]");
    var filter = function () {
      var term = search.value.trim().toLowerCase();
      var shown = 0;
      items.forEach(function (li) { var hit = li.textContent.toLowerCase().indexOf(term) !== -1; li.hidden = !hit; if (hit) { shown++; } });
      if (empty) { empty.hidden = shown > 0; }
    };
    switcher.addEventListener("toggle", function () { if (switcher.open) { search.value = ""; search.dispatchEvent(new Event("input")); search.focus(); } });
    var url = search.getAttribute("data-lb-switcher-url");
    var list = switcher.querySelector("[data-lb-switcher-list]");
    var heading = switcher.querySelector("[data-lb-switcher-heading]");
    if (url && list) {
      var recents = list.innerHTML;
      var timer = null;
      var latest = 0;
      var failed = search.getAttribute("data-lb-failed") || "";
      search.addEventListener("input", function () {
        clearTimeout(timer);
        var term = search.value.trim();
        if (heading) { heading.hidden = term !== ""; }
        if (term === "") { latest++; list.innerHTML = recents; return; }
        timer = setTimeout(function () {
          var seq = ++latest;
          fetch(url + "?q=" + encodeURIComponent(term), { credentials: "same-origin", headers: { "Accept": "text/html" } })
            .then(function (response) { if (!response.ok) { throw new Error(response.status); } return response.text(); })
            .then(function (html) { if (seq === latest) { list.innerHTML = html; } })
            .catch(function () {
              if (seq !== latest) { return; }
              var note = document.createElement("p");
              note.className = "lb-none";
              note.textContent = failed;
              list.replaceChildren(note);
            });
        }, 250);
      });
    } else {
      search.addEventListener("input", filter);
    }
    search.addEventListener("keydown", function (event) {
      if (event.key === "Escape") { switcher.open = false; switcher.querySelector("summary").focus(); }
      if (event.key === "Enter") {
        event.preventDefault();
        var first = switcher.querySelector("[data-lb-switcher-list] li:not([hidden]) a");
        if (first) { window.location.href = first.href; }
      }
    });
    document.addEventListener("click", function (event) { if (switcher.open && !switcher.contains(event.target)) { switcher.open = false; } });
  });

  document.querySelectorAll("[data-lb-filter-rows]").forEach(function (input) {
    var head = input.closest(".lb-tenants-head");
    var table = head && head.nextElementSibling;
    if (!table) { return; }
    var rows = table.querySelectorAll("tbody tr");
    input.addEventListener("input", function () {
      var term = input.value.trim().toLowerCase();
      rows.forEach(function (row) { row.hidden = row.textContent.toLowerCase().indexOf(term) === -1; });
    });
  });

  document.querySelectorAll("[data-lb-diagnostics]").forEach(function (dialog) {
    var tabs = dialog.querySelectorAll("[data-lb-diagnostics-tab]");
    var panels = dialog.querySelectorAll("[data-lb-diagnostics-panel]");
    function show(name) {
      tabs.forEach(function (tab) { tab.setAttribute("aria-selected", tab.getAttribute("data-lb-diagnostics-tab") === name ? "true" : "false"); });
      panels.forEach(function (panel) { panel.hidden = panel.getAttribute("data-lb-diagnostics-panel") !== name; });
    }
    function open(anchor) {
      show("page");
      if (!dialog.open) dialog.showModal();
      var item = anchor && document.getElementById("lb-diagnostic-" + anchor);
      if (item) item.scrollIntoView({ block: "center" });
    }
    tabs.forEach(function (tab) { tab.addEventListener("click", function () { show(tab.getAttribute("data-lb-diagnostics-tab")); }); });
    document.querySelectorAll("[data-lb-diagnostics-open]").forEach(function (button) { button.addEventListener("click", function () { open(null); }); });
    document.querySelectorAll("[data-lb-diagnostic]").forEach(function (node) {
      node.style.cursor = "pointer";
      node.addEventListener("click", function (event) { event.preventDefault(); open(node.getAttribute("data-lb-diagnostic")); });
    });
  });
});
