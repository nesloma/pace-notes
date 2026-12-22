import { h } from "../dom.js";
import { icon } from "../icons.js";
import { MapboxMap } from "./mapbox-map.js";
import { StageMap } from "./stage-map.js";

/**
 * A map plus its one control: "recenter", shown only after the user moves it.
 * One panel is carried from preview to drive so the map loads once.
 */
export class MapPanel {
  #map;
  #home = "overview";
  #route = null;
  #recenter = h("button.recenter", { type: "button", hidden: true, onclick: () => this.#goHome() },
    icon("recenter"), "Recenter");
  el = h("div.map-panel");

  constructor(token) {
    this.usesToken = Boolean(token);
    const surface = h("div.map-surface");
    this.el.append(surface, this.#recenter);
    this.#map = token ? new MapboxMap(surface, token) : new StageMap(surface);
    this.#map.onPan(() => (this.#recenter.hidden = false));
  }

  setRoute(route) {
    if (route === this.#route) return;
    const moved = route.path !== this.#route?.path;
    this.#route = route;
    this.#map.setRoute(route);
    if (moved) this.#goHome();
  }

  setCar(point, heading) {
    this.#map.setCar(point, heading);
  }

  overview() {
    this.#home = "overview";
    this.#goHome();
  }

  follow() {
    this.#home = "follow";
    this.#goHome();
  }

  #goHome() {
    this.#recenter.hidden = true;
    this.#map[this.#home]();
  }

  destroy() {
    this.#map.destroy();
    this.el.remove();
  }
}
