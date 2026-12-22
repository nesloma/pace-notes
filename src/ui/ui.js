import { h, setText } from "./dom.js";
import { MapPanel } from "./map/map-panel.js";
import { driveScreen } from "./screens/drive.js";
import { homeScreen } from "./screens/home.js";
import { notesScreen } from "./screens/notes.js";
import { previewScreen } from "./screens/preview.js";
import { settingsSheet, tokenSheet } from "./screens/settings.js";
import { summaryScreen } from "./screens/summary.js";

const SCREENS = {
  home: homeScreen,
  preview: previewScreen,
  notes: notesScreen,
  drive: driveScreen,
  summary: summaryScreen,
};
const KEEPS_MAP = new Set(["preview", "notes", "drive"]);

/**
 * mapToken() returns the raw Mapbox token, or nothing. Without it every map is
 * the plain drawn one.
 *
 * A screen is { el, update(state), drive?(view, route), leave?() }. It is built
 * when shown and updated in place after that.
 */
export function createUI(root, actions, { mapToken = () => null } = {}) {
  const slot = h("div.slot");
  const notice = createNotice(actions);
  const settings = settingsSheet(actions);
  let state = null;
  let shown = null;
  let shownName = null;
  let map = null;
  let afterToken = null; // what the user was trying to do when we asked for a token

  const token = tokenSheet(actions, () => {
    afterToken = null;
    token.update(state, false);
  });

  const context = {
    actions,
    /** Runs `job` now, or once the user has added a token. */
    withToken(job) {
      if (state.token) return job();
      afterToken = job;
      token.update(state, true);
    },
    mapFor(route) {
      const wanted = route.kind === "demo" ? null : mapToken() || null;
      if (map && map.usesToken !== Boolean(wanted)) dropMap();
      map ??= new MapPanel(wanted);
      return map;
    },
  };

  function dropMap() {
    map?.destroy();
    map = null;
  }

  function show(name) {
    shown?.leave?.();
    if (!KEEPS_MAP.has(name)) dropMap();
    const first = shown === null;
    shown = SCREENS[name](context, state);
    shownName = name;
    document.body.dataset.screen = name;
    slot.replaceChildren(shown.el);
    // Tell screen readers where they are, without scrolling or a visible ring.
    if (!first) shown.el.querySelector("h1")?.focus({ preventScroll: true });
  }

  root.replaceChildren(slot, notice.el, settings.el, token.el);

  return {
    render(next) {
      state = next;
      if (state.screen !== shownName) show(state.screen);
      shown.update(state);

      const job = state.token && !state.busy ? afterToken : null;
      if (job) afterToken = null;
      token.update(state, Boolean(afterToken));
      settings.update(state);
      notice.update(state, state.settingsOpen || Boolean(afterToken));
      // app.js is still inside its own render call, so let that finish first.
      if (job) queueMicrotask(job);
    },
    drive(view, route) {
      if (shownName === "drive") shown.drive(view, route);
    },
  };
}

/** The one place for "working on it" and "that failed". Takes space; never covers a control. */
function createNotice(actions) {
  const text = h("p", {});
  const cancel = h("button.quiet", { type: "button", onclick: () => actions.cancel() }, "Cancel");
  const dismiss = h("button.quiet", { type: "button", onclick: () => actions.dismissError() }, "OK");
  const el = h("div.notice", {}, h("div.notice-text", { "aria-live": "polite" }, text), cancel, dismiss);
  return {
    el,
    update({ busy, error }, sheetOpen) {
      const message = sheetOpen ? null : (busy ?? error);
      el.classList.toggle("is-shown", Boolean(message));
      el.classList.toggle("is-busy", Boolean(message && busy));
      setText(text, message ?? "");
      cancel.hidden = !busy;
      dismiss.hidden = Boolean(busy);
    },
  };
}
