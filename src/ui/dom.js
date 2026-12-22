const SVG = "http://www.w3.org/2000/svg";

/** h("button.primary", { onclick, "aria-label": "Go" }, "Go", icon) */
export function h(selector, props = {}, ...children) {
  const [tag, ...classes] = selector.split(".");
  return assemble(document.createElement(tag || "div"), classes, props, children);
}

export function svg(selector, props = {}, ...children) {
  const [tag, ...classes] = selector.split(".");
  return assemble(document.createElementNS(SVG, tag), classes, props, children);
}

function assemble(node, classes, props, children) {
  if (classes.length) node.classList.add(...classes);
  for (const [key, value] of Object.entries(props)) {
    if (value === null || value === undefined || value === false) continue;
    if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
    else node.setAttribute(key, value === true ? "" : value);
  }
  node.append(...children.flat().filter((child) => child || child === 0));
  return node;
}

/** Writes only when the text differs, so 10 Hz updates cost nothing when still. */
export function setText(node, text) {
  if (node.textContent !== text) node.textContent = text;
}

let ids = 0;
export const uniqueId = (prefix) => `${prefix}-${(ids += 1)}`;

/**
 * A single choice shown as a row of buttons. Real radio inputs, so arrow keys
 * and screen readers work. options: [{ value, label, content?, grade? }]
 */
export function choice(legend, options, onPick) {
  const name = uniqueId("choice");
  const inputs = new Map();
  const el = h(
    "fieldset.choice",
    {},
    h("legend", {}, legend),
    h(
      "div.choice-row",
      {},
      options.map(({ value, label, content, grade }) => {
        const input = h("input", { type: "radio", name, onchange: () => onPick(value) });
        inputs.set(value, input);
        if (content) input.setAttribute("aria-label", label);
        return h("label", { "data-grade": grade }, input, h("span", {}, content ?? label));
      }),
    ),
  );
  return {
    el,
    set(value) {
      for (const [key, input] of inputs) input.checked = key === value;
    },
  };
}

export function toggle(label, onChange) {
  const input = h("input", { type: "checkbox", role: "switch", onchange: () => onChange(input.checked) });
  return {
    el: h("label.toggle", {}, h("span", {}, label), input),
    set: (on) => (input.checked = on),
  };
}
