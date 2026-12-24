import { noteLine, tulip } from "../corner.js";
import { choice, h } from "../dom.js";
import { icon } from "../icons.js";

const LOOPS = [
  { name: "Short", min: 3, max: 25 },
  { name: "Medium", min: 25, max: 50 },
  { name: "Long", min: 50, max: 75 },
];

// Purely an illustration of what the app does.
const SAMPLE = [
  { dir: "R", grade: 4, angle: 48, shape: null },
  { dir: "L", grade: 1, angle: 178, shape: "hairpin" },
  { dir: "R", grade: 3, angle: 85, shape: null, long: true },
];

export function homeScreen({ actions, withToken }) {
  let loop = LOOPS[1];

  const field = h("input.field", {
    id: "destination",
    type: "search",
    enterkeyhint: "go",
    autocomplete: "off",
    autocapitalize: "words",
    placeholder: "Place or address",
    "aria-labelledby": "where",
  });
  const search = h(
    "form.where",
    {
      onsubmit(event) {
        event.preventDefault();
        const text = field.value.trim();
        if (!text) return field.focus();
        field.blur();
        withToken(() => actions.findRoute(text));
      },
    },
    field,
    h("button.primary", { type: "submit" }, "Go"),
  );

  const lengths = choice(
    "Loop length",
    LOOPS.map((size) => ({
      value: size,
      label: `${size.name}, ${size.min} to ${size.max} miles`,
      content: [size.name, h("small", {}, `${size.min}–${size.max} mi`)],
    })),
    (size) => (loop = size),
  );
  lengths.set(loop);

  const el = h(
    "main.screen.home",
    {},
    h(
      "div.home-lead",
      {},
      h(
        "header.home-bar",
        {},
        h("p.wordmark", {}, "Pace Notes"),
        h("button.icon-button", { type: "button", "aria-label": "Settings", onclick: () => actions.openSettings() },
          icon("settings")),
      ),
      h("h1", { id: "where", tabindex: "-1" }, "Where to?"),
      search,
    ),
    h(
      "div.home-more",
      {},
      h(
        "section.loop",
        { "aria-labelledby": "loop-title" },
        h("h2", { id: "loop-title" }, "Or find me a winding loop"),
        lengths.el,
        h("button.secondary", { type: "button", onclick: () => withToken(() => actions.findLoop(loop)) },
          "Find a loop"),
      ),
      h(
        "button.demo",
        { type: "button", onclick: () => actions.startDemo() },
        h(
          "span.demo-strip",
          { "aria-hidden": "true" },
          SAMPLE.map((corner) =>
            h("span.demo-cell", {}, tulip(corner), h("span", {}, noteLine(corner, "numeric"))),
          ),
        ),
        h(
          "span.demo-text",
          {},
          h("span", {}, h("strong", {}, "Try the demo"), h("small", {}, "A made-up road. Works offline.")),
          icon("next"),
        ),
      ),
    ),
  );

  return { el, update() {} };
}
