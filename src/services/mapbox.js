const HOST = "https://api.mapbox.com";

const MESSAGES = {
  token: "Mapbox did not accept that token. Check it in settings.",
  secret: "That is not a public Mapbox token. Public tokens start with pk.",
  offline: "Could not reach Mapbox. Check your connection and try again.",
  limited: "Too many map requests just now. Wait a minute and try again.",
  noRoad: "There is no road near one of those places.",
  noRoute: "No drivable route was found between those places.",
  tooFar: "That route is too long. Try somewhere closer.",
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

  /** The best match for a business, place or address, preferring ones close to `near`. */
  async search(text, near, { signal } = {}) {
    // Longer text is refused.
    const q = String(text ?? "").trim().slice(0, 256);
    if (!q) return null;
    const query = { q, limit: 1 };
    if (near) query.proximity = coordinate(near);

    const { features } = await this.#get("/search/searchbox/v1/forward", query, signal);
    const match = features?.[0];
    const point = match?.geometry?.coordinates;
    if (!Number.isFinite(point?.[0]) || !Number.isFinite(point?.[1])) return null;
    const { name, place_formatted: area } = match.properties ?? {};
    return {
      name: [name, area].filter(Boolean).join(", ") || q,
      point: [point[0], point[1]],
    };
  }

  /**
   * Driving routes through `points`. Points between the first and last only
   * shape the route: the car passes through without stopping or turning round.
   */
  async directions(points, { alternatives = false, signal } = {}) {
    const query = { geometries: "geojson", overview: "full" };
    if (points.length === 2) {
      query.alternatives = Boolean(alternatives);
    } else {
      query.continue_straight = true;
    }
    const stops = points.map(coordinate).join(";");
    const body = await this.#get(`/directions/v5/mapbox/driving/${stops}`, query, signal);

    if (body.code === "NoSegment") throw new Error(MESSAGES.noRoad);
    const routes = (body.routes ?? []).filter(
      (route) => route.geometry?.coordinates?.length >= 2,
    );
    if (body.code === "NoRoute" || !routes.length) throw new Error(MESSAGES.noRoute);
    return routes.map((route) => ({
      points: route.geometry.coordinates,
      length: route.distance,
      duration: route.duration,
    }));
  }

  async #get(path, query, signal) {
    const params = new URLSearchParams({ ...query, access_token: this.#token });
    let response;
    let body = null;
    try {
      response = await this.#fetch(`${HOST}${path}?${params}`, { signal });
      body = await response.json();
    } catch (error) {
      if (error?.name === "AbortError") throw error;
      // The original error is dropped on purpose: it may quote the URL.
      if (!response) throw new Error(MESSAGES.offline);
    }
    if (response.ok && body) return body;
    throw new Error(messageFor(response.status, body));
  }
}

function messageFor(status, body) {
  if (status === 401 || status === 403) return MESSAGES.token;
  if (status === 429) return MESSAGES.limited;
  if (body?.code === "NoSegment") return MESSAGES.noRoad;
  if (body?.code === "NoRoute") return MESSAGES.noRoute;
  if (status === 422 && /maximum distance/i.test(body?.message)) return MESSAGES.tooFar;
  return MESSAGES.failed;
}

const coordinate = (point) => `${point[0].toFixed(6)},${point[1].toFixed(6)}`;
