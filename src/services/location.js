const OPTIONS = { enableHighAccuracy: true, timeout: 15_000, maximumAge: 0 };

/** Seconds on the clock used for every fix and tick in a drive. */
export const now = () => performance.now() / 1000;

export function currentFix() {
  return new Promise((resolve, reject) => {
    if (!navigator.geolocation) return reject(new Error("This device has no location service."));
    navigator.geolocation.getCurrentPosition(
      (position) => resolve(toFix(position)),
      (error) => reject(explain(error)),
      { ...OPTIONS, maximumAge: 5_000 },
    );
  });
}

/** Returns a function that stops watching. onError gets { message, fatal }. */
export function watchFixes(onFix, onError) {
  if (!navigator.geolocation) {
    const error = Object.assign(new Error("This device has no location service."), { fatal: true });
    setTimeout(() => onError(error));
    return () => {};
  }
  const id = navigator.geolocation.watchPosition(
    (position) => onFix(toFix(position)),
    (error) => onError(explain(error)),
    OPTIONS,
  );
  return () => navigator.geolocation.clearWatch(id);
}

function toFix({ coords, timestamp }) {
  // Some browsers report timestamps on another clock; only trust a believable age.
  const age = (Date.now() - timestamp) / 1000;
  return {
    point: [coords.longitude, coords.latitude],
    accuracy: coords.accuracy,
    speed: Number.isFinite(coords.speed) && coords.speed >= 0 ? coords.speed : null,
    heading: Number.isFinite(coords.heading) && coords.heading >= 0 ? coords.heading : null,
    time: now() - (age > 0 && age < 10 ? age : 0),
  };
}

function explain({ code }) {
  if (code === 1) {
    return Object.assign(
      new Error("Location is turned off for this site. Allow it in your browser settings."),
      { fatal: true },
    );
  }
  return Object.assign(new Error("Can't get a GPS position. Move to a clearer view of the sky."), {
    fatal: false,
  });
}
