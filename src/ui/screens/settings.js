import { choice, h, setText, toggle } from "../dom.js";
import { icon } from "../icons.js";

function sheet(title, onClose, ...content) {
  const el = h(
    "dialog.sheet",
    {
      "aria-label": title,
      oncancel(event) {
        event.preventDefault(); // Escape: let the state close it
        onClose();
      },
      onclick: (event) => event.target === el && onClose(),
    },
    h(
      "div.sheet-body",
      {},
      h(
        "header.sheet-head",
        {},
        h("h2", { tabindex: "-1", autofocus: true }, title),
        h("button.icon-button", { type: "button", "aria-label": "Close", onclick: onClose }, icon("close")),
      ),
      ...content,
    ),
  );
  return {
    el,
    show(open) {
      if (open && !el.open) el.showModal();
      if (!open && el.open) el.close();
    },
  };
}

function tokenForm(actions, id) {
  const field = h("input.field", {
    id,
    type: "text",
    autocomplete: "off",
    autocapitalize: "off",
    autocorrect: "off",
    spellcheck: "false",
    placeholder: "pk.…",
  });
  const status = h("p.form-status", { "aria-live": "polite" });
  const save = h("button.primary", { type: "submit" }, "Save");
  const label = h("label", { for: id }, "Mapbox public token");
  const el = h(
    "form.token-form",
    {
      onsubmit(event) {
        event.preventDefault();
        if (field.value.trim()) actions.saveToken(field.value);
        else field.focus();
      },
    },
    label,
    h("div.where", {}, field, save),
    status,
    h("a.link", { href: "https://account.mapbox.com/access-tokens/", target: "_blank", rel: "noopener" },
      "Get a free token from Mapbox"),
  );
  return {
    el,
    update({ token, busy, error }) {
      setText(label, token ? `Mapbox public token (saved: ${token})` : "Mapbox public token");
      setText(status, busy ?? error ?? "");
      status.classList.toggle("is-error", !busy && Boolean(error));
      save.disabled = Boolean(busy);
    },
    clear: () => (field.value = ""),
  };
}

/** Asked for only when something needs it. */
export function tokenSheet(actions, onClose) {
  const form = tokenForm(actions, "token-needed");
  const { el, show } = sheet(
    "This needs a map",
    onClose,
    h("p", {}, "Search, directions and the real map come from Mapbox. Paste your own public token once. It stays on this phone."),
    form.el,
  );
  return {
    el,
    update(state, open) {
      form.update(state);
      if (!open) form.clear();
      show(open);
    },
  };
}

export function settingsSheet(actions) {
  const sound = toggle("Speak the notes", (on) => actions.setPref("sound", on));
  const winding = toggle("Prefer winding routes", (on) => actions.setPref("preferWinding", on));
  const wording = choice(
    "How notes are worded",
    [
      { value: "numeric", label: "“Left 3”" },
      { value: "descriptive", label: "“Left medium”" },
    ],
    (value) => actions.setPref("wording", value),
  );
  const form = tokenForm(actions, "token-settings");
  const { el, show } = sheet(
    "Settings",
    () => actions.closeSettings(),
    wording.el,
    h("p.hint", {}, "1 is the tightest corner, 6 the gentlest."),
    sound.el,
    winding.el,
    form.el,
  );
  return {
    el,
    update(state) {
      wording.set(state.prefs.wording);
      sound.set(state.prefs.sound);
      winding.set(state.prefs.preferWinding);
      form.update(state);
      if (!state.settingsOpen) form.clear();
      show(state.settingsOpen);
    },
  };
}
