import test from "node:test";
import assert from "node:assert/strict";
import { Mapbox } from "../src/services/mapbox.js";

const TOKEN = "pk.test-token";
const A = [-122.4, 45.2];
const B = [-122.5, 45.3];

function fake(body, status = 200) {
  const calls = [];
  const fetch = async (url, options) => {
    calls.push({ url: new URL(url), signal: options.signal });
    return new Response(typeof body === "string" ? body : JSON.stringify(body), { status });
  };
  return { fetch, calls, mapbox: new Mapbox(TOKEN, fetch) };
}
const route = (distance) => ({
  geometry: { type: "LineString", coordinates: [A, B] },
  distance,
  duration: 60,
});

async function failure(promise) {
  const error = await promise.then(() => assert.fail("should reject"), (reason) => reason);
  assert.equal(error.cause, undefined);
  assert.doesNotMatch(`${error.message}${error.stack}`, /test-token|https?:|access_token/);
  return error.message;
}

test("check accepts a valid public token", async () => {
  const { mapbox, calls } = fake({ code: "TokenValid" });
  await mapbox.check();
  assert.equal(calls[0].url.pathname, "/tokens/v2");
  assert.equal(calls[0].url.searchParams.get("access_token"), TOKEN);
});

test("check rejects invalid and secret tokens", async () => {
  assert.match(await failure(fake({ code: "TokenInvalid" }).mapbox.check()), /did not accept/);
  const { fetch, calls } = fake({ code: "TokenValid" });
  assert.match(await failure(new Mapbox("sk.test-token", fetch).check()), /public/);
  assert.equal(calls.length, 0);
});

test("search returns the first match, biased to a nearby point", async () => {
  const { mapbox, calls } = fake({
    features: [
      {
        geometry: { type: "Point", coordinates: B },
        properties: { name: "Estacada", place_formatted: "Oregon, United States" },
      },
    ],
  });
  assert.deepEqual(await mapbox.search(" Estacada & co ", A), {
    name: "Estacada, Oregon, United States",
    point: B,
  });
  const query = calls[0].url.searchParams;
  assert.equal(query.get("q"), "Estacada & co");
  assert.equal(query.get("proximity"), "-122.400000,45.200000");
  await mapbox.search("Estacada");
  assert.equal(calls[1].url.searchParams.has("proximity"), false);
});

test("search gives null when nothing matches or nothing was typed", async () => {
  const { mapbox, calls } = fake({ features: [] });
  assert.equal(await mapbox.search("nowhere at all"), null);
  assert.equal(await mapbox.search("  "), null);
  assert.equal(calls.length, 1);
});

test("directions asks for full geometry and alternatives between two points", async () => {
  const { mapbox, calls } = fake({ code: "Ok", routes: [route(100), route(120)] });
  const routes = await mapbox.directions([A, B], { alternatives: true });
  assert.deepEqual(routes[1], { points: [A, B], length: 120, duration: 60 });
  const { pathname, searchParams } = calls[0].url;
  assert.equal(
    pathname,
    "/directions/v5/mapbox/driving/-122.400000,45.200000;-122.500000,45.300000",
  );
  assert.equal(searchParams.get("geometries"), "geojson");
  assert.equal(searchParams.get("overview"), "full");
  assert.equal(searchParams.get("alternatives"), "true");
  assert.equal(searchParams.has("waypoints"), false);
});

test("directions passes straight through intermediate points", async () => {
  const { mapbox, calls } = fake({ code: "Ok", routes: [route(100)] });
  await mapbox.directions([A, B, [-122.6, 45.2], A], { alternatives: true });
  const query = calls[0].url.searchParams;
  assert.equal(query.has("waypoints"), false);
  assert.equal(query.get("continue_straight"), "true");
  assert.equal(query.has("alternatives"), false);
});

test("failures become plain messages without the token", async () => {
  const cases = [
    [{ message: "Not Authorized - Invalid Token" }, 401, /token/],
    [{ message: "Forbidden" }, 403, /account/],
    [{ message: "Too Many Requests" }, 429, /Wait a minute/],
    [{ code: "NoSegment", message: "x" }, 200, /no road near/],
    [{ code: "NoRoute", routes: [] }, 200, /No drivable route/],
    [{ code: "InvalidInput", message: "Route exceeds maximum distance limitation" }, 422, /too long/],
    [{ code: "InvalidInput", message: "Coordinate is invalid" }, 422, /different place or length/],
    ["<html>oops</html>", 502, /Try again/],
    ["<html>hotel wifi</html>", 200, /connection/],
    ["", 200, /connection/],
    [{}, 200, /No drivable route/],
    [{ code: "Ok", routes: {} }, 200, /No drivable route/],
    [{ code: "Ok", routes: [null, { geometry: null }] }, 200, /No drivable route/],
    [{ code: "Ok", routes: [{ geometry: { coordinates: [A, null] } }] }, 200, /No drivable route/],
  ];
  for (const [body, status, expected] of cases) {
    assert.match(await failure(fake(body, status).mapbox.directions([A, B])), expected);
  }
  const offline = new Mapbox(TOKEN, async (url) => {
    throw new TypeError(`Failed to fetch ${url}`);
  });
  assert.match(await failure(offline.search("x")), /connection/);
});

test("only an answer about the roads is marked unroutable", async () => {
  const reason = (body, status) => fake(body, status).mapbox.directions([A, B]).catch((e) => e);
  assert.equal((await reason({ code: "NoSegment" }, 422)).unroutable, true);
  assert.equal((await reason({ code: "NoRoute" }, 200)).unroutable, true);
  assert.equal((await reason({}, 429)).unroutable, undefined);
});

test("a connection that stalls or drops part way is reported, not waited on for ever", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const never = new Promise(() => {});
  for (const fetch of [() => never, async () => ({ ok: true, status: 200, json: () => never })]) {
    const search = failure(new Mapbox(TOKEN, fetch).search("x"));
    await new Promise(setImmediate);
    t.mock.timers.tick(20_000);
    assert.match(await search, /connection/);
  }
  const json = async () => {
    throw new TypeError("Load failed");
  };
  const dropped = new Mapbox(TOKEN, async () => ({ ok: true, status: 200, json }));
  assert.match(await failure(dropped.search("x")), /connection/);
});

test("search takes the nearest of several places with the same name", async () => {
  const place = (name, area, coordinates) => ({
    geometry: { coordinates },
    properties: { name, place_formatted: area },
  });
  const features = [
    place("Springfield", "Illinois", [-89.6, 39.8]),
    place("Springfield Road", "Oregon", [-122.41, 45.2]),
    place("springfield", "Oregon", [-123, 44]),
    { geometry: null },
  ];
  const { mapbox } = fake({ features });
  assert.equal((await mapbox.search("springfield", A)).name, "springfield, Oregon");
  assert.equal((await mapbox.search("springfield")).name, "Springfield, Illinois");
  assert.equal(await fake({ features: {} }).mapbox.search("x"), null);
});

test("directions can avoid road types, and wraps longitudes past the antimeridian", async () => {
  const { mapbox, calls } = fake({ code: "Ok", routes: [route(100)] });
  await mapbox.directions([[179.99, -17], [180.02, -17]], { avoid: ["motorway", "ferry"] });
  assert.match(calls[0].url.pathname, /179\.990000,-17\.000000;-179\.980000,-17\.000000$/);
  assert.equal(calls[0].url.searchParams.get("exclude"), "motorway,ferry");
});

test("every method passes the signal on and rethrows AbortError untouched", async () => {
  const abort = new DOMException("stopped", "AbortError");
  const { signal } = new AbortController();
  const signals = [];
  const mapbox = new Mapbox(TOKEN, async (_, options) => {
    signals.push(options.signal);
    throw abort;
  });
  const isAbort = (error) => error === abort;
  await assert.rejects(mapbox.check({ signal }), isAbort);
  await assert.rejects(mapbox.search("x", A, { signal }), isAbort);
  await assert.rejects(mapbox.directions([A, B], { signal }), isAbort);
  assert.deepEqual(signals, [signal, signal, signal]);

  const midBody = new Mapbox(TOKEN, async () => ({
    ok: true,
    status: 200,
    json: async () => {
      throw abort;
    },
  }));
  await assert.rejects(midBody.search("x"), isAbort);
});

test("the default fetch is called with the right binding", async (t) => {
  const original = globalThis.fetch;
  t.after(() => (globalThis.fetch = original));
  const mapbox = new Mapbox(TOKEN);
  globalThis.fetch = async function () {
    assert.ok(this === undefined || this === globalThis);
    return new Response(JSON.stringify({ code: "TokenValid" }));
  };
  await mapbox.check();
});
