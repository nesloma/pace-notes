import { h } from "../dom.js";
import { clock, miles, mph } from "../format.js";
import { topBar } from "./bar.js";

/** Laid out like the time card a crew hands in at the end of a stage. */
export function summaryScreen({ actions }, { summary }) {
  const { name, finished, stats, canSave } = summary;
  const box = (label, value, unit) =>
    h("div", {}, h("dt", {}, label), h("dd", {}, value, unit && h("small", {}, ` ${unit}`)));
  const [distance, unit] = miles(stats.distance).split(" ");
  const el = h(
    "main.screen.summary",
    {},
    topBar(finished ? "Finish" : "Drive ended"),
    h(
      "div.summary-scroll",
      {},
      h("h2", {}, name),
      h(
        "dl.time-card",
        {},
        box("Time", clock(stats.time)),
        box("Distance", distance, unit),
        box("Corners called", String(stats.called)),
        box("Top speed", mph(stats.topSpeed), "mph"),
      ),
    ),
    h(
      "div.buttons",
      {},
      canSave && h("button.secondary", { type: "button", onclick: () => actions.saveRecording() }, "Save recording"),
      h("button.primary", { type: "button", onclick: () => actions.goHome() }, "Done"),
    ),
  );
  return { el, update() {} };
}
