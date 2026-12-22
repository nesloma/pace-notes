import { GRADE_COLORS, noteLine, roadDrawing, shapeWord, tulip } from "../corner.js";
import { choice, h, setText, toggle } from "../dom.js";
import { count, miles } from "../format.js";
import { icon } from "../icons.js";
import { topBar } from "./bar.js";

const FILTERS = [
  { value: "all", label: "All", test: () => true },
  { value: "tight", label: "1 to 3", test: (corner) => corner.tightGrade <= 3 },
  { value: "changed", label: "Changed", test: (corner) => corner.reviewed },
];
const REMARKS = ["crest", "bump", "narrow", "don’t cut", "junction"];
const REMARK_LIMIT = 80;

/** A roadbook page: one ruled line per corner. Tap a line to correct it. */
export function notesScreen({ actions }, { route }) {
  const list = h("ol.notes-list");
  const empty = h("p.empty", { hidden: true });
  const rows = new Map(); // corner id -> { el, key, corner }
  let filter = FILTERS[0];
  let current = { route, wording: "numeric" };

  const filters = choice("Show", FILTERS, (value) => {
    filter = FILTERS.find((candidate) => candidate.value === value);
    applyFilter();
    list.parentNode.scrollTop = 0;
  });
  filters.set("all");
  const title = topBar("Notes", { onBack: () => actions.closeNotes(), backLabel: "Back to route" });
  const editor = noteEditor(actions, {
    step: (id, by) => {
      const shown = visible();
      const at = shown.findIndex((corner) => corner.id === id);
      // A corner can drop out of the filter while it is being edited.
      if (at < 0) return shown[0];
      return shown[at + by];
    },
    closed: (id) => {
      const row = rows.get(id);
      if (!row || row.el.hidden) return;
      row.el.scrollIntoView({ block: "nearest" });
      row.el.firstChild.focus({ preventScroll: true });
    },
  });

  const el = h(
    "main.screen.notes",
    {},
    title,
    h("div.filters", {}, filters.el),
    h("div.notes-scroll", {}, list, empty),
    editor.el,
  );

  const visible = () => current.route.corners.filter(filter.test);

  function applyFilter() {
    let shown = 0;
    for (const { el, corner } of rows.values()) {
      el.hidden = !filter.test(corner);
      if (!el.hidden) shown += 1;
    }
    empty.hidden = shown > 0;
    setText(empty, filter.value === "changed" ? "You haven’t changed any notes." : "No corners here.");
  }

  function drawRow(corner, wording) {
    return h(
      "button.note",
      { type: "button", onclick: () => editor.open(corner.id), "data-muted": corner.muted },
      h("span.note-at", {}, miles(corner.entry)),
      tulip(corner),
      h(
        "span.note-text",
        {},
        h("span", {}, noteLine(corner, wording)),
        (corner.muted || corner.reviewed) && h("small", {}, corner.muted ? "Not called" : "Changed"),
      ),
      h("span.grade", { "data-grade": corner.tightGrade, "aria-hidden": "true" }, String(corner.tightGrade)),
    );
  }

  return {
    el,
    leave: () => editor.close(),
    update({ route, prefs }) {
      if (!route) return;
      current = { route, wording: prefs.wording };
      setText(title.querySelector("h1"), count(route.corners.length, "corner"));
      for (const corner of route.corners) {
        const key = JSON.stringify([
          prefs.wording, corner.dir, corner.grade, corner.tightGrade, corner.shape, corner.change,
          corner.long, corner.remark, corner.muted, corner.reviewed,
        ]);
        let row = rows.get(corner.id);
        if (!row) {
          row = { el: h("li") };
          rows.set(corner.id, row);
          list.append(row.el);
        }
        row.corner = corner;
        if (row.key === key) continue;
        row.key = key;
        row.el.replaceChildren(drawRow(corner, prefs.wording));
      }
      applyFilter();
      editor.update(route, prefs.wording);
    },
  };
}

function noteEditor(actions, { step, closed }) {
  let route = null;
  let wording = "numeric";
  let id = null;
  const corner = () => route?.corners.find((candidate) => candidate.id === id);

  // Corrections are stored against the map's own version of the corner, so
  // each save carries the whole note, not just the field that changed.
  function save(change) {
    const { dir, grade, shape, remark, muted } = corner();
    actions.saveReview(id, { dir, grade, shape, remark, muted, ...change });
  }

  const heading = h("h2", { tabindex: "-1", autofocus: true, "aria-live": "polite" });
  const where = h("p.hint");
  const road = h("figure", {}, h("div"), h("figcaption", {}, "On the map"));
  const note = h("figure", {}, h("div"), h("figcaption", {}, "Your note"));
  const direction = choice(
    "Direction",
    [{ value: "L", label: "Left" }, { value: "R", label: "Right" }],
    (dir) => save({ dir }),
  );
  const grade = choice(
    "Grade, 1 is tightest",
    [1, 2, 3, 4, 5, 6].map((n) => ({ value: n, label: String(n), grade: n })),
    // Hairpins and squares are only ever 1 or 2.
    (n) => save(n > 2 ? { grade: n, shape: null } : { grade: n }),
  );
  const shape = choice(
    "Shape",
    [
      { value: null, label: "Curve" },
      { value: "square", label: "Square" },
      { value: "hairpin", label: "Hairpin" },
    ],
    (value) => save({ shape: value }),
  );
  const remark = h("input.field", {
    id: "remark",
    type: "text",
    maxlength: REMARK_LIMIT,
    enterkeyhint: "done",
    autocomplete: "off",
    placeholder: "Said after the note",
    onchange: () => save({ remark: remark.value.trim() || null }),
    onkeydown: (event) => event.key === "Enter" && remark.blur(),
  });
  const chips = h(
    "div.chips",
    {},
    REMARKS.map((text) =>
      h("button.chip", { type: "button", onclick: () => save({ remark: text }) }, text),
    ),
  );
  const called = toggle("Call this corner", (on) => save({ muted: !on }));
  const reset = h("button.quiet", { type: "button", onclick: () => actions.resetReview(id) }, "Reset to map");
  const previous = h("button.icon-button", { type: "button", "aria-label": "Previous corner", onclick: () => go(-1) },
    icon("back"));
  const next = h("button.icon-button", { type: "button", "aria-label": "Next corner", onclick: () => go(1) },
    icon("next"));
  const scroller = h(
    "div.editor-scroll",
    {},
    h("div.editor-drawings", {}, road, note),
    h(
      "div.editor-fields",
      {},
      direction.el,
      grade.el,
      shape.el,
      h("div.remark", {}, h("label", { for: "remark" }, "Remark"), remark, chips),
      called.el,
    ),
  );

  const el = h(
    "dialog.sheet.editor",
    { "aria-label": "Edit note", onclick: (event) => event.target === el && el.close(), onclose: () => closed(id) },
    h(
      "div.sheet-body",
      {},
      h("header.sheet-head", {}, previous, h("div", {}, heading, where), next),
      scroller,
      h("div.buttons", {}, reset, h("button.primary", { type: "button", onclick: () => el.close() }, "Done")),
    ),
  );

  function go(by) {
    document.activeElement?.blur(); // commits a half-typed remark to the right corner
    const target = step(id, by);
    if (!target) return;
    id = target.id;
    draw();
  }

  function draw() {
    const c = corner();
    if (!c) return;
    setText(heading, noteLine(c, wording));
    setText(where, `${miles(c.entry)} from the start${shapeWord(c) ? `, grade ${c.grade}` : ""}`);
    road.firstChild.replaceChildren(roadDrawing(route.path, c));
    note.firstChild.replaceChildren(tulip(c));
    note.style.setProperty("--grade", GRADE_COLORS[c.tightGrade]);
    direction.set(c.dir);
    grade.set(c.grade);
    shape.set(c.shape);
    if (document.activeElement !== remark) remark.value = c.remark ?? "";
    called.set(!c.muted);
    reset.disabled = !c.reviewed;
    previous.disabled = !step(id, -1);
    next.disabled = !step(id, 1);
  }

  return {
    el,
    open(cornerId) {
      id = cornerId;
      draw();
      el.showModal();
      scroller.scrollTop = 0;
    },
    close: () => el.open && el.close(),
    update(nextRoute, nextWording) {
      route = nextRoute;
      wording = nextWording;
      if (el.open) draw();
    },
  };
}
