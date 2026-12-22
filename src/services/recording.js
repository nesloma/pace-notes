const MAX_FIXES = 40_000; // about 11 hours at one per second

/**
 * Everything needed to replay a drive through the engine: the route, the raw
 * fixes, and what was said.
 */
export class Recording {
  constructor(route, wording) {
    this.route = route;
    this.wording = wording;
    this.fixes = [];
    this.calls = [];
  }

  add(fix) {
    if (this.fixes.length < MAX_FIXES) this.fixes.push(fix);
  }

  called(time, s, text) {
    this.calls.push({ time, s: Math.round(s), text });
  }

  get worthSaving() {
    return this.fixes.length > 1;
  }

  download() {
    const data = {
      format: "pace-notes-drive",
      version: 1,
      savedAt: new Date().toISOString(),
      wording: this.wording,
      route: {
        name: this.route.name,
        kind: this.route.kind,
        duration: this.route.duration,
        points: this.route.path.points,
        corners: this.route.corners,
      },
      fixes: this.fixes,
      calls: this.calls,
    };
    const url = URL.createObjectURL(new Blob([JSON.stringify(data)], { type: "application/json" }));
    const link = document.createElement("a");
    link.href = url;
    link.download = `drive-${data.savedAt.slice(0, 16).replace(/[T:]/g, "-")}.json`;
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
  }
}
