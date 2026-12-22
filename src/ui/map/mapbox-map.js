import { slice } from "../../core/path.js";
import { GRADE_COLORS } from "../corner.js";
import { StageMap } from "./stage-map.js";

/*
 * The real map. Mapbox arrives late, or not at all, so every call is recorded
 * and replayed once the style is up. If it cannot load, a StageMap takes over
 * and nobody above needs to know.
 */

const VERSION = "v3.36.0";
const BASE = `https://api.mapbox.com/mapbox-gl-js/${VERSION}/mapbox-gl`;
const STYLE = "mapbox://styles/mapbox/navigation-night-v1";
const PATIENCE = 12_000; // ms to load before giving up
const FOLLOW_ZOOM = 15.6;

let library = null;

function loadLibrary() {
  library ??= new Promise((resolve, reject) => {
    const css = document.createElement("link");
    css.rel = "stylesheet";
    css.href = `${BASE}.css`;
    const script = document.createElement("script");
    script.src = `${BASE}.js`;
    script.onload = () => (window.mapboxgl ? resolve(window.mapboxgl) : reject(new Error("No mapboxgl")));
    script.onerror = () => {
      css.remove();
      script.remove();
      library = null; // try again next time
      reject(new Error("The map could not load."));
    };
    document.head.append(css, script);
  });
  return library;
}

export class MapboxMap {
  #container;
  #holder = document.createElement("div");
  #map = null;
  #marker = null;
  #fallback = null;
  #ready = false;
  #destroyed = false;
  #route = null;
  #car = null;
  #mode = "overview";
  #onPan = null;
  #timer = 0;
  #resizer = null;

  constructor(container, token) {
    this.#container = container;
    this.#holder.className = "mapbox-map";
    container.append(this.#holder);
    this.#timer = setTimeout(() => this.#giveUp(), PATIENCE);
    this.#start(token);
  }

  async #start(token) {
    try {
      const mapboxgl = await loadLibrary();
      if (this.#destroyed || this.#fallback) return;
      const start = this.#car?.point ?? this.#route?.path.points[0] ?? [0, 0];
      const map = new mapboxgl.Map({
        accessToken: token,
        container: this.#holder,
        style: STYLE,
        center: start,
        zoom: 11,
        attributionControl: false,
        pitchWithRotate: false,
      });
      this.#map = map;
      map.addControl(new mapboxgl.AttributionControl({ compact: true }), "top-right");
      map.on("error", () => !this.#ready && this.#giveUp());
      map.on("load", () => this.#loaded(mapboxgl));
      for (const type of ["dragstart", "zoomstart", "rotatestart"]) {
        map.on(type, (event) => event.originalEvent && this.#panned());
      }
      this.#resizer = new ResizeObserver(() => {
        map.resize();
        if (this.#ready) this.#frame(0);
      });
      this.#resizer.observe(this.#holder);
    } catch {
      this.#giveUp();
    }
  }

  #loaded(mapboxgl) {
    if (this.#destroyed || this.#fallback) return;
    clearTimeout(this.#timer);
    const map = this.#map;
    const line = { "line-cap": "round", "line-join": "round" };
    const width = (base) => ["interpolate", ["linear"], ["zoom"], 9, base * 0.45, 15, base];
    const gentleFirst = ["-", 0, ["get", "grade"]];
    map.addSource("route", { type: "geojson", data: collection([]) });
    map.addSource("bends", { type: "geojson", data: collection([]) });
    map.addSource("grades", { type: "geojson", data: collection([]) });
    map.addLayer({
      id: "route-edge", type: "line", source: "route", layout: line,
      paint: { "line-color": "#0b0d0b", "line-width": width(16) },
    });
    map.addLayer({
      id: "route", type: "line", source: "route", layout: line,
      paint: { "line-color": "#c3cac3", "line-width": width(10) },
    });
    map.addLayer({
      id: "bends", type: "line", source: "bends",
      layout: { ...line, "line-sort-key": gentleFirst },
      paint: { "line-color": ["get", "color"], "line-width": width(11) },
    });
    map.addLayer({
      id: "grades", type: "symbol", source: "grades",
      layout: {
        "text-field": ["to-string", ["get", "grade"]],
        "text-font": ["DIN Pro Bold", "Arial Unicode MS Bold"],
        "text-size": 17,
        "text-padding": 6,
        "symbol-sort-key": ["get", "grade"],
      },
      paint: { "text-color": ["get", "color"], "text-halo-color": "#0b0d0b", "text-halo-width": 3 },
    });
    const car = document.createElement("div");
    car.className = "map-car";
    this.#marker = new mapboxgl.Marker({ element: car, rotationAlignment: "map", pitchAlignment: "map" });
    this.#ready = true;
    if (this.#route) this.#showRoute();
    if (this.#car) this.#showCar();
    this.#frame(0);
  }

  #giveUp() {
    if (this.#destroyed || this.#fallback || this.#ready) return;
    clearTimeout(this.#timer);
    this.#tearDown();
    this.#fallback = new StageMap(this.#container);
    this.#fallback.onPan(() => this.#onPan?.());
    if (this.#route) this.#fallback.setRoute(this.#route);
    if (this.#car) this.#fallback.setCar(this.#car.point, this.#car.heading);
    if (this.#mode === "follow") this.#fallback.follow();
    else this.#fallback.overview();
  }

  setRoute(route) {
    this.#route = route;
    if (this.#fallback) return this.#fallback.setRoute(route);
    if (!this.#ready) return;
    this.#showRoute();
    if (this.#mode === "overview") this.#frame(500);
  }

  setCar(point, heading) {
    if (!point) return;
    this.#car = { point, heading: heading ?? this.#car?.heading ?? 0 };
    if (this.#fallback) return this.#fallback.setCar(point, heading);
    if (!this.#ready) return;
    this.#showCar();
    if (this.#mode === "follow") this.#frame(200);
  }

  overview() {
    this.#mode = "overview";
    if (this.#fallback) this.#fallback.overview();
    else if (this.#ready) this.#frame(500);
  }

  follow() {
    this.#mode = "follow";
    if (this.#fallback) this.#fallback.follow();
    else if (this.#ready) this.#frame(500);
  }

  onPan(fn) {
    this.#onPan = fn;
  }

  destroy() {
    this.#destroyed = true;
    clearTimeout(this.#timer);
    this.#fallback?.destroy();
    this.#tearDown();
  }

  #tearDown() {
    this.#resizer?.disconnect();
    try {
      this.#map?.remove();
    } catch {
      // A map that failed to start may also fail to stop.
    }
    this.#map = null;
    this.#holder.remove();
  }

  #panned() {
    if (this.#mode === "free") return;
    this.#mode = "free";
    this.#onPan?.();
  }

  #showRoute() {
    const { path, corners } = this.#route;
    const shown = corners.filter((corner) => !corner.muted);
    const tag = (corner) => ({ grade: corner.tightGrade, color: GRADE_COLORS[corner.tightGrade] });
    this.#map.getSource("route").setData(feature("LineString", path.points));
    this.#map.getSource("bends").setData(
      collection(
        shown
          .filter((corner) => corner.exit > corner.entry)
          .map((corner) => feature("LineString", slice(path, corner.entry, corner.exit), tag(corner))),
      ),
    );
    this.#map
      .getSource("grades")
      .setData(collection(shown.map((corner) => feature("Point", corner.at, tag(corner)))));
  }

  #showCar() {
    this.#marker.setLngLat(this.#car.point).setRotation(this.#car.heading).addTo(this.#map);
  }

  #frame(duration) {
    const height = this.#holder.clientHeight;
    if (matchMedia("(prefers-reduced-motion: reduce)").matches && duration > 200) duration = 0;
    if (this.#mode === "follow" && this.#car) {
      this.#map.easeTo({
        center: this.#car.point,
        bearing: this.#car.heading,
        zoom: FOLLOW_ZOOM,
        pitch: 40,
        // Pushes the centre, and so the car, into the lower third.
        padding: { top: height * 0.5, bottom: 0, left: 0, right: 0 },
        duration,
        easing: (t) => t,
      });
    } else if (this.#mode === "overview" && this.#route) {
      let [west, south, east, north] = [Infinity, Infinity, -Infinity, -Infinity];
      for (const [lng, lat] of this.#route.path.points) {
        west = Math.min(west, lng);
        east = Math.max(east, lng);
        south = Math.min(south, lat);
        north = Math.max(north, lat);
      }
      this.#map.setPadding({ top: 0, bottom: 0, left: 0, right: 0 });
      this.#map.fitBounds([[west, south], [east, north]], {
        padding: Math.min(40, height * 0.14),
        bearing: 0,
        pitch: 0,
        maxZoom: 15,
        duration,
      });
    }
  }
}

const feature = (type, coordinates, properties = {}) => ({
  type: "Feature",
  properties,
  geometry: { type, coordinates },
});
const collection = (features) => ({ type: "FeatureCollection", features });
