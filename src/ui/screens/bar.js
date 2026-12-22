import { h } from "../dom.js";
import { icon } from "../icons.js";

/** The black strip across the top of a parked screen. */
export function topBar(title, { onBack, backLabel = "Back", action } = {}) {
  return h(
    "header.top-bar",
    {},
    onBack && h("button.icon-button", { type: "button", "aria-label": backLabel, onclick: onBack }, icon("back")),
    h("h1", { tabindex: "-1" }, title),
    action,
  );
}
