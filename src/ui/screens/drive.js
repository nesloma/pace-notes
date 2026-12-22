import { gradeMark, noteLine, shapeWord, tulip } from "../corner.js";
import { h, setText, svg } from "../dom.js";
import { cornerDistance, miles, mph } from "../format.js";
import { icon } from "../icons.js";

const AFTER = 3; // smaller calls shown behind the next one
const COUNTDOWN = 300; // metres over which the bar empties
const CHANGE_OF_MIND = 6_000; // ms before "end drive?" goes away

const HOLD = {
  waiting: ["Waiting for GPS", "Notes start once your position is known."],
  "weak-gps": ["Weak GPS", "Notes are paused until the signal improves."],
  locating: ["Finding your place", "Notes start once it’s clear where you are on the route."],
  off: ["Off route", "Notes are paused. Rejoin the line on the map."],
  "wrong-way": ["Wrong way", "Notes are paused. You’re going back along the route."],
  finished: ["Finish", "End of the route."],
};

const SIGNS = {
  search: "M50 8a42 42 0 1 1-.1 0M50 34a16 16 0 1 1-.1 0",
  off: "M34 92V60L78 22M78 22H50M78 22V50M22 14l20 20M42 14L22 34",
  "wrong-way": "M74 90V44a24 24 0 0 0-48 0V84M26 88L8 66M26 88L44 66",
  finished: "M22 94V8H82V54H22M52 8V54M22 31H82",
};

export function driveScreen({ actions, mapFor }) {
  const next = nextCall();
  const after = Array.from({ length: AFTER }, laterCall);
  const later = h("ol.later", {}, after.map((call) => call.el));
  const calls = h("section.calls", { "aria-label": "Next corners" }, next.el, later);
  const hold = holdBoard();
  const status = h("p.visually-hidden", { role: "status" });
  const mapSlot = h("div.map-slot");
  const speed = h("b", {}, "0");
  const speedUnit = h("small", {}, "mph");

  const sound = h("button.drive-button", { type: "button" });
  const stop = h("button.drive-button.stop", { type: "button", onclick: () => confirming(true) },
    h("i", { "aria-hidden": "true" }), "Stop");
  const keep = h("button.drive-button.keep", { type: "button", onclick: () => confirming(false) }, "Keep going");
  const end = h("button.drive-button.end", { type: "button", onclick: () => actions.stopDrive() }, "End drive");
  // "Keep going" sits where Stop was: a double tap, or a bump, changes nothing.
  const controls = h("div.controls", {}, stop, h("p.speed", {}, speed, speedUnit), sound);
  const confirm = h("div.controls.confirm", { hidden: true }, keep, end);

  let timer = 0;
  function confirming(on) {
    clearTimeout(timer);
    if (on) timer = setTimeout(() => confirming(false), CHANGE_OF_MIND);
    const hadFocus = confirm.contains(document.activeElement) || controls.contains(document.activeElement);
    controls.hidden = on;
    confirm.hidden = !on;
    if (hadFocus) (on ? keep : stop).focus();
  }

  const el = h(
    "main.screen.drive",
    {},
    h("h1.visually-hidden", { tabindex: "-1" }, "Driving"),
    status,
    h("div.board", {}, calls, hold.el),
    mapSlot,
    h("div.control-bar", {}, controls, confirm),
  );

  let map = null;
  let wording = "numeric";
  let soundOn = null;
  let lastStatus = null;

  function setStatus(name) {
    if (name === lastStatus) return;
    lastStatus = name;
    const on = name === "on";
    calls.hidden = !on;
    hold.el.hidden = on;
    if (!on) hold.show(name);
    status.textContent = on ? "On route. Notes are running." : HOLD[name].join(". ");
  }

  sound.addEventListener("click", () => actions.setPref("sound", !soundOn));
  setStatus("waiting");

  return {
    el,
    leave: () => clearTimeout(timer),
    update({ route, prefs }) {
      wording = prefs.wording;
      if (soundOn !== prefs.sound) {
        soundOn = prefs.sound;
        sound.replaceChildren(icon(soundOn ? "sound" : "muted"), h("span", {}, soundOn ? "Sound" : "Silent"));
        sound.setAttribute("aria-pressed", String(soundOn));
        sound.setAttribute("aria-label", "Spoken notes");
      }
      if (!route) return;
      setText(speedUnit, route.kind === "demo" ? "mph, demo" : "mph");
      map = mapFor(route);
      map.setRoute(route);
      if (map.el.parentNode !== mapSlot) {
        mapSlot.replaceChildren(map.el);
        map.follow();
      }
    },
    drive(view, route) {
      setStatus(view.status);
      setText(speed, mph(view.speed ?? 0));
      if (view.point) map?.setCar(view.point, view.heading);
      if (view.status !== "on") return;
      const ahead = view.next.filter(({ corner }) => !corner.muted);
      next.show(ahead[0], wording, route.path.length - view.s);
      after.forEach((call, i) => call.show(ahead[i + 1]));
    },
  };
}

/** The dominant call: road shape, grade, distance, and the note as spoken. */
function nextCall() {
  const sign = h("div.sign");
  const grade = h("b.call-grade");
  const value = h("b");
  const unit = h("small");
  const line = h("p.call-line");
  const bar = h("div.countdown", { "aria-hidden": "true" }, h("i"));
  const el = h(
    "div.next-call",
    {},
    sign,
    h("div.call-figures", {}, grade, h("p.call-distance", {}, value, unit)),
    line,
    bar,
  );
  let drawn = null;

  return {
    el,
    show(call, wording, remaining) {
      const corner = call?.corner ?? null;
      if (drawn !== corner) {
        drawn = corner;
        el.classList.toggle("is-clear", !corner);
        sign.replaceChildren(...(corner ? [tulip(corner)] : []));
        if (corner) {
          el.dataset.grade = corner.tightGrade;
          grade.classList.toggle("is-word", Boolean(shapeWord(corner)));
          grade.classList.toggle("is-change", !shapeWord(corner) && corner.change?.kind === "tightens");
          grade.textContent = gradeMark(corner);
          line.textContent = noteLine(corner, wording);
        } else {
          delete el.dataset.grade;
          grade.textContent = "";
          line.textContent = "No more corners";
        }
      }
      if (!corner) {
        const [amount, name] = miles(Math.max(0, remaining)).split(" ");
        setText(value, amount);
        setText(unit, `${name} to finish`);
        return;
      }
      const here = call.distance < 5;
      const { value: amount, unit: name } = cornerDistance(call.distance);
      setText(value, here ? "Now" : amount);
      setText(unit, here ? "" : name);
      bar.firstChild.style.transform = `scaleX(${Math.min(1, call.distance / COUNTDOWN).toFixed(3)})`;
    },
  };
}

function laterCall() {
  const sign = h("div.sign");
  const grade = h("b");
  const distance = h("span");
  const el = h("li", {}, sign, h("div", {}, grade, distance));
  let drawn;
  return {
    el,
    show(call) {
      const corner = call?.corner ?? null;
      if (drawn !== corner) {
        drawn = corner;
        el.classList.toggle("is-empty", !corner);
        sign.replaceChildren(...(corner ? [tulip(corner)] : []));
        grade.classList.toggle("is-word", Boolean(corner && shapeWord(corner)));
        grade.textContent = corner ? gradeMark(corner) : "";
        if (corner) el.dataset.grade = corner.tightGrade;
        else delete el.dataset.grade;
      }
      const { value, unit } = corner ? cornerDistance(call.distance) : { value: "", unit: "" };
      setText(distance, corner ? `${value} ${unit}` : "");
    },
  };
}

/** Replaces the calls whenever we cannot vouch for them. */
function holdBoard() {
  const shape = svg("path", {
    fill: "none", stroke: "currentColor", "stroke-width": 11, "stroke-linejoin": "round", "stroke-linecap": "round",
  });
  const title = h("b");
  const detail = h("p");
  const el = h(
    "section.hold",
    {},
    svg("svg", { viewBox: "0 0 100 100", "aria-hidden": "true" }, shape),
    h("div", {}, title, detail),
  );
  return {
    el,
    show(status) {
      el.dataset.status = status;
      shape.setAttribute("d", SIGNS[status] ?? SIGNS.search);
      [title.textContent, detail.textContent] = HOLD[status];
    },
  };
}
