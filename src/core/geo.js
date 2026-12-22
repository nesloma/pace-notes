// Points are [longitude, latitude]. Everything in core is SI: metres, seconds,
// m/s, and compass degrees (0 = north, clockwise).

const EARTH_RADIUS = 6_371_008.8;

export const rad = (degrees) => (degrees * Math.PI) / 180;
export const deg = (radians) => (radians * 180) / Math.PI;
export const clamp = (value, low, high) => Math.min(high, Math.max(low, value));

/** Signed smallest turn from one heading to another, in (-180, 180]. Right is positive. */
export function turnBetween(from, to) {
  const delta = (((to - from) % 360) + 360) % 360;
  return delta > 180 ? delta - 360 : delta;
}

/** Flat-earth offset in metres from origin to point. Good to well under 0.1% at road scale. */
export function offset(origin, point) {
  const midLatitude = rad((origin[1] + point[1]) / 2);
  return {
    x: rad(turnBetween(origin[0], point[0])) * Math.cos(midLatitude) * EARTH_RADIUS,
    y: rad(point[1] - origin[1]) * EARTH_RADIUS,
  };
}

export function distance(a, b) {
  const { x, y } = offset(a, b);
  return Math.hypot(x, y);
}

export function heading(a, b) {
  const { x, y } = offset(a, b);
  return (deg(Math.atan2(x, y)) + 360) % 360;
}

/** The point `metres` away from `origin` along a compass heading. */
export function travel(origin, compass, metres) {
  const latitude = origin[1] + deg((metres * Math.cos(rad(compass))) / EARTH_RADIUS);
  const midLatitude = rad((origin[1] + latitude) / 2);
  const longitude =
    origin[0] + deg((metres * Math.sin(rad(compass))) / (EARTH_RADIUS * Math.cos(midLatitude)));
  return [longitude, latitude];
}
