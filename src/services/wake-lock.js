/** Keeps the screen on until the returned function is called. */
export function keepAwake() {
  let lock = null;
  let released = false;

  const request = async () => {
    if (released || document.visibilityState !== "visible" || !navigator.wakeLock) return;
    try {
      lock = await navigator.wakeLock.request("screen");
      if (released) lock.release();
    } catch {
      // Low battery or unsupported: the drive still works, the screen may dim.
    }
  };

  // The browser drops the lock whenever the page is hidden.
  document.addEventListener("visibilitychange", request);
  request();
  return () => {
    released = true;
    document.removeEventListener("visibilitychange", request);
    lock?.release().catch(() => {});
  };
}
