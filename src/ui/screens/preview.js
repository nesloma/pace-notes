import { stageStrip } from "../corner.js";
import { h, uniqueId } from "../dom.js";
import { duration, miles } from "../format.js";
import { topBar } from "./bar.js";

export function previewScreen({ actions, mapFor }, { plan }) {
  const mapSlot = h("div.map-slot");
  const list = h("div.options", { role: "radiogroup", "aria-label": "Routes" });
  let drawn = [];

  const el = h(
    "main.screen.preview",
    {},
    topBar(plan.title, { onBack: () => actions.goHome(), backLabel: "Back to start" }),
    mapSlot,
    h(
      "div.panel",
      {},
      h("div.panel-scroll", {}, list),
      h(
        "div.panel-foot",
        {},
        h("p.safety", {},
          "Notes are drafts from map geometry. They can’t see grip, surface or traffic. Road laws apply."),
        h(
          "div.buttons",
          {},
          h("button.secondary", { type: "button", onclick: () => actions.openNotes() }, "Check notes"),
          h("button.primary", { type: "button", onclick: () => actions.startDrive() }, "Start"),
        ),
      ),
    ),
  );

  const name = uniqueId("route");
  function drawOption({ id, label, route, curviness }) {
    const stat = (value, unit) => h("span.stat", {}, h("b", {}, value), ` ${unit}`);
    const [distance, distanceUnit] = miles(route.path.length).split(" ");
    const called = route.corners.filter((corner) => !corner.muted).length;
    const input = h("input", { type: "radio", name, value: id, onchange: () => actions.selectOption(id) });
    const el = h(
      "label.option",
      {},
      input,
      h("span.option-name", {}, label),
      h(
        "span.option-stats",
        {},
        stat(distance, distanceUnit),
        stat(duration(route.duration), ""),
        stat(String(called), called === 1 ? "corner" : "corners"),
        h("span.stat", { "aria-label": `Curviness ${Math.round(curviness)} out of 100` }, "curvy ",
          h("b", {}, String(Math.round(curviness)))),
      ),
      stageStrip(route),
    );
    return { id, input, el };
  }

  return {
    el,
    update({ plan, route }) {
      if (!plan || !route) return;
      const key = plan.options.map((option) => option.route);
      if (key.length !== drawn.key?.length || key.some((r, i) => r !== drawn.key[i])) {
        drawn = plan.options.map(drawOption);
        drawn.key = key;
        list.replaceChildren(...drawn.map((option) => option.el));
      }
      for (const { id, input } of drawn) input.checked = id === plan.selectedId;

      const map = mapFor(route);
      if (map.el.parentNode !== mapSlot) {
        mapSlot.replaceChildren(map.el);
        map.overview();
      }
      map.setRoute(route);
    },
  };
}
