import { GRADE_COLORS } from "../corner.js";

/*
 * The route on its own, drawn on a canvas. No tiles, no network. This is also
 * what the driver gets when the real map cannot load, so it must stand alone.
 */

const EARTH_RADIUS = 6_371_008.8;
const RADIANS = Math.PI / 180;
const CHUNK = 64; // points per culling box
const FOLLOW_AHEAD = 420; // metres of road visible ahead of the car
const CAR_HEIGHT = 0.76; // car sits this far down the map when following
const SETTLE = 0.22; // seconds for the camera to cover about two thirds of a move

export class StageMap {
  #canvas = document.createElement("canvas");
  #context = this.#canvas.getContext("2d");
  #container;
  #width = 0;
  #height = 0;
  #origin = null;
  #line = null; // { x, y, boxes }
  #corners = [];
  #car = null;
  #carTarget = null;
  #mode = "overview";
  #camera = null; // { x, y, heading, scale } looking at the middle of the map
  #target = null;
  #bounds = null;
  #onPan = null;
  #pointers = new Map();
  #frame = 0;
  #lastFrame = 0;
  #resizer;
  #calm = matchMedia("(prefers-reduced-motion: reduce)");

  constructor(container) {
    this.#container = container;
    this.#canvas.className = "stage-map";
    this.#canvas.setAttribute("role", "img");
    this.#canvas.setAttribute("aria-label", "Map of the route");
    container.append(this.#canvas);
    this.#resizer = new ResizeObserver(() => this.#resize());
    this.#resizer.observe(container);
    this.#listen();
    this.#resize();
  }

  setRoute(route) {
    const { points, s } = route.path;
    this.#origin = points[0];
    const count = points.length;
    const x = new Float64Array(count);
    const y = new Float64Array(count);
    const boxes = [];
    const bounds = emptyBox();
    for (let i = 0; i < count; i += 1) {
      const p = this.#project(points[i]);
      x[i] = p.x;
      y[i] = p.y;
      grow(bounds, p.x, p.y);
    }
    for (let from = 0; from < count - 1; from += CHUNK) {
      const to = Math.min(count - 1, from + CHUNK);
      const box = { from, to, ...emptyBox() };
      for (let i = from; i <= to; i += 1) grow(box, x[i], y[i]);
      boxes.push(box);
    }
    this.#line = { x, y, boxes };
    this.#bounds = bounds;
    this.#corners = route.corners.map((corner) => {
      const from = firstAtOrAfter(s, corner.entry);
      const to = firstAtOrAfter(s, corner.exit);
      const line = [placeAt(x, y, s, corner.entry)];
      for (let i = from; i < to; i += 1) if (s[i] > corner.entry) line.push([x[i], y[i]]);
      line.push(placeAt(x, y, s, corner.exit));
      const [ax, ay] = placeAt(x, y, s, corner.apex);
      return { line, x: ax, y: ay, grade: corner.tightGrade, muted: corner.muted };
    });
    // Label the tightest first, so when space runs out the gentle ones give way.
    this.#corners.sort((a, b) => a.grade - b.grade);
    this.#aim();
  }

  setCar(point, heading) {
    if (!point || !this.#origin) return;
    const p = this.#project(point);
    this.#carTarget = { x: p.x, y: p.y, heading: heading ?? this.#carTarget?.heading ?? 0 };
    const jump = this.#car && Math.hypot(p.x - this.#car.x, p.y - this.#car.y) > 300;
    if (!this.#car || jump) {
      this.#car = { ...this.#carTarget };
      if (jump && this.#mode === "follow") this.#camera = null;
    }
    this.#aim();
  }

  overview() {
    this.#mode = "overview";
    this.#aim();
  }

  follow() {
    this.#mode = "follow";
    this.#aim();
  }

  onPan(fn) {
    this.#onPan = fn;
  }

  destroy() {
    cancelAnimationFrame(this.#frame);
    this.#frame = 0;
    this.#resizer.disconnect();
    this.#canvas.remove();
    this.#container = null;
  }

  #project(point) {
    return {
      x: (point[0] - this.#origin[0]) * RADIANS * EARTH_RADIUS * Math.cos(this.#origin[1] * RADIANS),
      y: (point[1] - this.#origin[1]) * RADIANS * EARTH_RADIUS,
    };
  }

  #resize() {
    if (!this.#container) return;
    const { clientWidth, clientHeight } = this.#container;
    if (!clientWidth || !clientHeight) return;
    const ratio = Math.min(3, devicePixelRatio || 1);
    this.#width = clientWidth;
    this.#height = clientHeight;
    this.#canvas.width = Math.round(clientWidth * ratio);
    this.#canvas.height = Math.round(clientHeight * ratio);
    this.#context.setTransform(ratio, 0, 0, ratio, 0, 0);
    if (this.#mode !== "free") this.#camera = null;
    this.#aim();
    this.#draw(); // resizing clears the canvas; do not show a blank frame
  }

  /** Works out where the camera should be, then lets it glide there. */
  #aim() {
    if (!this.#width || !this.#bounds) return;
    if (this.#mode === "overview") {
      const { left, right, bottom, top } = this.#bounds;
      const margin = Math.min(40, this.#width * 0.1, this.#height * 0.14);
      this.#target = {
        x: (left + right) / 2,
        y: (bottom + top) / 2,
        heading: 0,
        scale: Math.min(
          (this.#width - margin * 2) / Math.max(50, right - left),
          (this.#height - margin * 2) / Math.max(50, top - bottom),
          2,
        ),
      };
    } else if (this.#mode === "follow" && this.#carTarget) {
      const scale = (this.#height * CAR_HEIGHT) / FOLLOW_AHEAD;
      this.#target = { ...this.#carTarget, scale: Math.max(0.35, scale) };
    }
    this.#camera ??= this.#target && { ...this.#target };
    this.#wake();
  }

  #wake() {
    if (this.#frame || !this.#container) return;
    this.#lastFrame = 0;
    this.#frame = requestAnimationFrame(this.#tick);
  }

  #tick = (now) => {
    const elapsed = this.#lastFrame ? Math.min(0.1, (now - this.#lastFrame) / 1000) : 1 / 60;
    this.#lastFrame = now;
    const blend = this.#calm.matches ? 1 : 1 - Math.exp(-elapsed / SETTLE);
    let moving = false;
    if (this.#car && this.#carTarget) moving = glide(this.#car, this.#carTarget, blend) || moving;
    if (this.#camera && this.#target && this.#mode !== "free") {
      moving = glide(this.#camera, this.#target, blend) || moving;
    }
    this.#draw();
    this.#frame = moving && this.#container ? requestAnimationFrame(this.#tick) : 0;
  };

  #draw() {
    const camera = this.#camera;
    if (!camera || !this.#line) return;
    const c = this.#context;
    const [width, height] = [this.#width, this.#height];
    const cx = width / 2;
    const cy = this.#mode === "follow" ? height * CAR_HEIGHT : height / 2;
    const cos = Math.cos(camera.heading * RADIANS) * camera.scale;
    const sin = Math.sin(camera.heading * RADIANS) * camera.scale;
    const px = (x, y) => cx + (x - camera.x) * cos - (y - camera.y) * sin;
    const py = (x, y) => cy - (x - camera.x) * sin - (y - camera.y) * cos;

    c.fillStyle = "#1a1e1a";
    c.fillRect(0, 0, width, height);
    this.#drawGrid(px, py, cx, cy);

    const reach = (Math.hypot(width, height) / camera.scale) * 0.8;
    c.lineCap = "round";
    c.lineJoin = "round";
    c.beginPath();
    for (const box of this.#line.boxes) {
      if (
        box.left > camera.x + reach ||
        box.right < camera.x - reach ||
        box.bottom > camera.y + reach ||
        box.top < camera.y - reach
      ) {
        continue;
      }
      this.#trace(box, px, py);
    }
    const road = this.#mode === "overview" ? 5 : 11;
    c.strokeStyle = "#0b0d0b";
    c.lineWidth = road + 5;
    c.stroke();
    c.strokeStyle = "#8d958d";
    c.lineWidth = road;
    c.stroke();

    const visible = [];
    for (const corner of this.#corners) {
      const x = px(corner.x, corner.y);
      const y = py(corner.x, corner.y);
      if (corner.muted || x < -300 || y < -300 || x > width + 300 || y > height + 300) continue;
      visible.push([corner, x, y]);
    }
    // One stroke per grade. Gentle first, so a tight corner is never hidden under one.
    for (let grade = 6; grade >= 1; grade -= 1) {
      c.beginPath();
      for (const [corner] of visible) {
        if (corner.grade !== grade) continue;
        let lastX = Infinity;
        let lastY = Infinity;
        corner.line.forEach(([x, y], k) => {
          const nextX = px(x, y);
          const nextY = py(x, y);
          if (k === 0) c.moveTo(nextX, nextY);
          else if (k < corner.line.length - 1 && Math.abs(nextX - lastX) + Math.abs(nextY - lastY) < 1.5) return;
          else c.lineTo(nextX, nextY);
          lastX = nextX;
          lastY = nextY;
        });
      }
      c.strokeStyle = GRADE_COLORS[grade];
      c.lineWidth = road + (grade <= 2 ? 2 : 0);
      c.stroke();
    }

    const { x, y } = this.#line;
    const last = x.length - 1;
    this.#drawFlag(px(x[last], y[last]), py(x[last], y[last]));
    this.#drawStart(px(x[0], y[0]), py(x[0], y[0]));
    this.#drawLabels(visible);
    if (this.#car) this.#drawCar(px(this.#car.x, this.#car.y), py(this.#car.x, this.#car.y), camera);
  }

  #trace(box, px, py) {
    const { x, y } = this.#line;
    let lastX = px(x[box.from], y[box.from]);
    let lastY = py(x[box.from], y[box.from]);
    this.#context.moveTo(lastX, lastY);
    for (let i = box.from + 1; i <= box.to; i += 1) {
      const nextX = px(x[i], y[i]);
      const nextY = py(x[i], y[i]);
      // Points closer than a pixel or so add cost, not detail.
      if (i < box.to && Math.abs(nextX - lastX) + Math.abs(nextY - lastY) < 1.5) continue;
      this.#context.lineTo(nextX, nextY);
      lastX = nextX;
      lastY = nextY;
    }
  }

  /** Faint ground grid: the only thing on a bare map that shows movement. */
  #drawGrid(px, py, cx, cy) {
    const { x, y, scale } = this.#camera;
    const step = [100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000, 100000].find((m) => m * scale >= 48);
    if (!step) return;
    const reach = (Math.hypot(Math.max(cx, this.#width - cx), Math.max(cy, this.#height - cy)) / scale) * 1.05;
    const c = this.#context;
    c.beginPath();
    for (let gx = Math.ceil((x - reach) / step) * step; gx <= x + reach; gx += step) {
      c.moveTo(px(gx, y - reach), py(gx, y - reach));
      c.lineTo(px(gx, y + reach), py(gx, y + reach));
    }
    for (let gy = Math.ceil((y - reach) / step) * step; gy <= y + reach; gy += step) {
      c.moveTo(px(x - reach, gy), py(x - reach, gy));
      c.lineTo(px(x + reach, gy), py(x + reach, gy));
    }
    c.strokeStyle = "#262b26";
    c.lineWidth = 1;
    c.stroke();
  }

  #drawLabels(visible) {
    const c = this.#context;
    const placed = [];
    const size = this.#mode === "overview" ? 18 : 24;
    c.font = `800 ${size - 5}px system-ui, sans-serif`;
    c.textAlign = "center";
    c.textBaseline = "middle";
    for (const [corner, x, y] of visible) {
      if (x < 0 || y < 0 || x > this.#width || y > this.#height) continue;
      if (placed.some((p) => Math.abs(p[0] - x) < size * 1.5 && Math.abs(p[1] - y) < size * 1.5)) continue;
      placed.push([x, y]);
      c.fillStyle = "#0b0d0b";
      c.fillRect(x - size / 2 - 2, y - size / 2 - 2, size + 4, size + 4);
      c.fillStyle = GRADE_COLORS[corner.grade];
      c.fillRect(x - size / 2, y - size / 2, size, size);
      c.fillStyle = "#0b0d0b";
      c.fillText(String(corner.grade), x, y + 1);
    }
  }

  #drawStart(x, y) {
    const c = this.#context;
    c.beginPath();
    c.arc(x, y, 8, 0, Math.PI * 2);
    c.fillStyle = "#fff";
    c.fill();
    c.lineWidth = 4;
    c.strokeStyle = "#0b0d0b";
    c.stroke();
  }

  #drawFlag(x, y) {
    const c = this.#context;
    c.fillStyle = "#0b0d0b";
    c.fillRect(x - 13, y - 13, 26, 26);
    c.fillStyle = "#fff";
    for (let i = 0; i < 9; i += 2) c.fillRect(x - 11 + (i % 3) * 7.4, y - 11 + Math.floor(i / 3) * 7.4, 7.4, 7.4);
  }

  #drawCar(x, y, camera) {
    const c = this.#context;
    c.save();
    c.translate(x, y);
    c.rotate((this.#car.heading - camera.heading) * RADIANS);
    c.beginPath();
    c.moveTo(0, -20);
    c.lineTo(15, 16);
    c.lineTo(0, 8);
    c.lineTo(-15, 16);
    c.closePath();
    c.lineWidth = 7;
    c.strokeStyle = "#0b0d0b";
    c.stroke();
    c.fillStyle = "#fff";
    c.fill();
    c.restore();
  }

  #listen() {
    const canvas = this.#canvas;
    canvas.addEventListener("pointerdown", (event) => {
      canvas.setPointerCapture(event.pointerId);
      this.#pointers.set(event.pointerId, { x: event.offsetX, y: event.offsetY, moved: 0 });
    });
    canvas.addEventListener("pointermove", (event) => {
      const pointer = this.#pointers.get(event.pointerId);
      if (!pointer || !this.#camera) return;
      const next = { x: event.offsetX, y: event.offsetY };
      const dx = next.x - pointer.x;
      const dy = next.y - pointer.y;
      // A bump in the road should not knock the map out of follow mode.
      if (this.#mode !== "free" && Math.hypot(dx, dy) < 10) return;
      this.#release();
      const others = [...this.#pointers].filter(([id]) => id !== event.pointerId);
      if (others.length) {
        const other = others[0][1];
        const before = Math.hypot(pointer.x - other.x, pointer.y - other.y);
        const after = Math.hypot(next.x - other.x, next.y - other.y);
        if (before > 10 && after > 10) this.#zoom(after / before, other);
      } else {
        const { heading, scale } = this.#camera;
        const cos = Math.cos(heading * RADIANS);
        const sin = Math.sin(heading * RADIANS);
        this.#camera.x -= (dx * cos - dy * sin) / scale;
        this.#camera.y += (dx * sin + dy * cos) / scale;
      }
      Object.assign(pointer, next);
      this.#wake();
    });
    for (const type of ["pointerup", "pointercancel"]) {
      canvas.addEventListener(type, (event) => this.#pointers.delete(event.pointerId));
    }
    canvas.addEventListener(
      "wheel",
      (event) => {
        event.preventDefault();
        if (!this.#camera) return;
        this.#release();
        this.#zoom(Math.exp(-event.deltaY / 400), { x: event.offsetX, y: event.offsetY });
        this.#wake();
      },
      { passive: false },
    );
  }

  /** Hands the camera to the finger, keeping the picture where it was. */
  #release() {
    if (this.#mode === "free") return;
    if (this.#mode === "follow") {
      const up = (this.#height * (CAR_HEIGHT - 0.5)) / this.#camera.scale;
      this.#camera.x += Math.sin(this.#camera.heading * RADIANS) * up;
      this.#camera.y += Math.cos(this.#camera.heading * RADIANS) * up;
    }
    this.#mode = "free";
    this.#onPan?.();
  }

  #zoom(factor, about) {
    const camera = this.#camera;
    const scale = Math.min(6, Math.max(0.002, camera.scale * factor));
    const cos = Math.cos(camera.heading * RADIANS);
    const sin = Math.sin(camera.heading * RADIANS);
    const dx = about.x - this.#width / 2;
    const dy = about.y - this.#height / 2;
    const shift = 1 / camera.scale - 1 / scale;
    camera.x += (dx * cos - dy * sin) * shift;
    camera.y -= (dx * sin + dy * cos) * shift;
    camera.scale = scale;
  }
}

/** Moves `from` part of the way to `to`. Returns false once it has arrived. */
function glide(from, to, blend) {
  let moving = false;
  for (const key of Object.keys(to)) {
    let gap = to[key] - from[key];
    if (key === "heading") gap = ((((gap + 180) % 360) + 360) % 360) - 180;
    const close = key === "scale" ? to.scale * 0.001 : 0.05;
    if (Math.abs(gap) <= close) from[key] = to[key];
    else {
      from[key] += gap * blend;
      moving = true;
    }
  }
  return moving;
}

const emptyBox = () => ({ left: Infinity, right: -Infinity, bottom: Infinity, top: -Infinity });

function grow(box, x, y) {
  if (x < box.left) box.left = x;
  if (x > box.right) box.right = x;
  if (y < box.bottom) box.bottom = y;
  if (y > box.top) box.top = y;
}

function firstAtOrAfter(sorted, value) {
  let low = 0;
  let high = sorted.length - 1;
  while (low < high) {
    const middle = (low + high) >> 1;
    if (sorted[middle] < value) low = middle + 1;
    else high = middle;
  }
  return low;
}

function placeAt(x, y, s, at) {
  const i = Math.max(1, firstAtOrAfter(s, at));
  const t = Math.min(1, Math.max(0, (at - s[i - 1]) / (s[i] - s[i - 1])));
  return [x[i - 1] + (x[i] - x[i - 1]) * t, y[i - 1] + (y[i] - y[i - 1]) * t];
}
