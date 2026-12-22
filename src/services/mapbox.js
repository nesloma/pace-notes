import { distance, turnBetween } from "../core/geo.js";

const HOST = "https://api.mapbox.com";
const PATIENCE = 20_000; // ms to wait for an answer

const MESSAGES = {
  token: "Mapbox did not accept that token. Check it in settings.",
  forbidden: "Mapbox refused that token here. Check your Mapbox account and the token's URL limits.",
  secret: "That is not a public Mapbox token. Public tokens start with pk.",
  offline: "Could not reach Mapbox. Check your connection and try again.",
  limited: "Too many map requests just now. Wait a minute and try again.",
  noRoad: "There is no road near one of those places.",
  noRoute: "No drivable route was found between those places.",
  tooFar: "That route is too long. Try somewhere closer.",
  refused: "Mapbox could not use that request. Try a different place or length.",
  failed: "Mapbox could not handle that request. Try again in a moment.",
};

/**
 * Mapbox web APIs. Failures reject with an Error whose message can be shown to
 * the driver as it is. Messages and errors never carry the URL, which holds the token.
 */
export class Mapbox {
  #token;
  #fetch;

  constructor(token, fetch = (...args) => globalThis.fetch(...args)) {
    this.#token = String(token ?? "").trim();
    this.#fetch = fetch;
  }

  /** Resolves if the token is a valid public token, and rejects otherwise. */
  async check({ signal } = {}) {
    if (!this.#token.startsWith("pk.")) throw new Error(MESSAGES.secret);
    const { code } = await this.#get("/tokens/v2", {}, signal);
    if (code !== "TokenValid") throw new Error(MESSAGES.token);
  }

  /**
   * The best match for a business, place or address. Of several with the same
   * name, the one closest to `near`.
   */
  async search(text, near, { signal } = {}) {
    // Longer text is refused.
    const q = String(text ?? "").trim().slice(0, 256);
    if (!q) return null;
    const query = { q, limit: 5 };
    if (near) query.proximity = coordinate(near);

    const { features } = await this.#get("/search/searchbox/v1/forward", query, signal);
    const found = list(features)
      .filter((feature) => isPoint(feature?.geometry?.coordinates))
      .map(({ geometry, properties }) => ({ ...properties, point: geometry.coordinates.slice(0, 2) }));
    if (!found.length) return null;
    const isNamesake = ({ name }) => name?.toLowerCase() === found[0].name?.toLowerCase();
    const { name, place_formatted: area, point } = near
      ? found.filter(isNamesake).sort((a, b) => distance(near, a.point) - distance(near, b.point))[0]
      : found[0];
    return { name: [name, area].filter(Boolean).join(", ") || q, point };
  }

  /**
   * Driving routes through `points`. Points between the first and last only
   * shape the route: the car passes through without stopping, and turns round
   * there only at a dead end. `avoid` lists road types to keep off if possible,
   * e.g. ["motorway", "ferry"].
   */
  async directions(points, { alternatives = false, avoid = [], signal } = {}) {
    const query = { geometries: "geojson", overview: "full" };
    if (points.length === 2) {
      query.alternatives = Boolean(alternatives);
    } else {
      query.continue_straight = true;
    }
    if (avoid.length) query.exclude = avoid.join(",");
    const stops = points.map(coordinate).join(";");
    const body = await this.#get(`/directions/v5/mapbox/driving/${stops}`, query, signal);

    if (body.code === "NoSegment") throw unroutable(MESSAGES.noRoad);
    const routes = list(body.routes)
      .map((route) => ({
        points: list(route?.geometry?.coordinates).filter(isPoint),
        length: route?.distance,
        duration: route?.duration,
      }))
      .filter((route) => route.points.length >= 2);
    if (!routes.length) throw unroutable(MESSAGES.noRoute);
    return routes;
  }

  async #get(path, query, signal) {
    const params = new URLSearchParams({ ...query, access_token: this.#token });
    let response;
    let body = null;
    let timer;
    const late = new Promise((_, reject) => {
      timer = setTimeout(reject, PATIENCE, new Error("late"));
    });
    try {
      response = await Promise.race([this.#fetch(`${HOST}${path}?${params}`, { signal }), late]);
      body = await Promise.race([response.json(), late]);
    } catch (error) {
      if (error?.name === "AbortError") throw error;
      // The original error is dropped on purpose: it may quote the URL.
      if (!(response && error instanceof SyntaxError)) throw new Error(MESSAGES.offline);
    } finally {
      clearTimeout(timer);
    }
    if (response.ok && body) return body;
    throw errorFor(response.status, body);
  }
}

function errorFor(status, body) {
  if (status === 401) return new Error(MESSAGES.token);
  if (status === 403) return new Error(MESSAGES.forbidden);
  if (status === 429) return new Error(MESSAGES.limited);
  if (body?.code === "NoSegment") return unroutable(MESSAGES.noRoad);
  if (body?.code === "NoRoute") return unroutable(MESSAGES.noRoute);
  if (status === 422 && /maximum distance/i.test(body?.message)) return new Error(MESSAGES.tooFar);
  // A sign-in page, as on hotel wifi, answers 200 without any JSON.
  if (status < 300) return new Error(MESSAGES.offline);
  return new Error(status < 500 ? MESSAGES.refused : MESSAGES.failed);
}

/** Mapbox answered, but the roads do not allow it: asking elsewhere may work. */
const unroutable = (message) => Object.assign(new Error(message), { unroutable: true });

const list = (value) => (Array.isArray(value) ? value : []);
const isPoint = (value) => Number.isFinite(value?.[0]) && Number.isFinite(value?.[1]);
// A loop near the antimeridian can be worked out past 180 degrees.
const coordinate = ([lng, lat]) => `${turnBetween(0, lng).toFixed(6)},${lat.toFixed(6)}`;
