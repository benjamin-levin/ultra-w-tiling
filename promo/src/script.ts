import {spring} from 'remotion';

export const FPS = 30;
export const DURATION = 1470;
export const DW = 1760;
export const DH = 495;
export const BAR = 40;
export const ACCENT = '#1fb6ff';

export type Rect = {x: number; y: number; w: number; h: number};
export type Grid = {cols: number; rows: number};
export type Span = {c0: number; c1: number; r0: number; r1: number};

export const BASE: Grid = {cols: 8, rows: 2};
export const clamp = (v: number, a: number, b: number) => Math.min(b, Math.max(a, v));
export const easeOut = (t: number) => 1 - Math.pow(1 - clamp(t, 0, 1), 3);
export const easeInOut = (t: number) => {
  t = clamp(t, 0, 1);
  return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
};

/* ---------------- cursor ---------------- */
type KF = [number, number, number];
const K: KF[] = [
  [190, 900, 430], [214, 790, 245], [220, 790, 245],
  [252, 900, 200], [285, 560, 170], [305, 560, 170], [330, 1210, 380], [345, 1210, 380],
  [368, 1210, 380], [394, 1330, 85], [400, 1330, 85],
  [425, 1210, 150], [440, 1210, 150],
  [484, 260, 95], [490, 260, 95],
  [520, 110, 150], [535, 110, 150],
  [574, 150, 305], [580, 150, 305],
  [610, 110, 381], [625, 110, 381],
  [664, 660, 75], [670, 660, 75],
  [700, 300, 150], [708, 300, 150], [740, 800, 360], [770, 1000, 380], [790, 1000, 380],
  [829, 1600, 85], [835, 1600, 85],
  [850, 1560, 110], [872, 1300, 200], [895, 1450, 170], [900, 1450, 170],
  [930, 1450, 170],
  [950, 1400, 190], [990, 1350, 220], [1040, 1400, 160], [1085, 1380, 150], [1115, 1650, 380], [1132, 1650, 380],
  [1160, 1650, 380],
];
const tangent = (i: number): [number, number] => {
  const a = K[i - 1], b = K[i], c = K[i + 1];
  if (!a || !c) return [0, 0];
  if ((a[1] === b[1] && a[2] === b[2]) || (c[1] === b[1] && c[2] === b[2])) return [0, 0];
  const dt = c[0] - a[0];
  return [(c[1] - a[1]) / dt, (c[2] - a[2]) / dt];
};
export function cursorAt(f: number): {x: number; y: number} {
  if (f <= K[0][0]) return {x: K[0][1], y: K[0][2]};
  for (let i = 0; i < K.length - 1; i++) {
    const p = K[i], q = K[i + 1];
    if (f <= q[0]) {
      const h = q[0] - p[0];
      const t = (f - p[0]) / h;
      const m0 = tangent(i), m1 = tangent(i + 1);
      const t2 = t * t, t3 = t2 * t;
      const h00 = 2 * t3 - 3 * t2 + 1, h10 = t3 - 2 * t2 + t, h01 = -2 * t3 + 3 * t2, h11 = t3 - t2;
      return {
        x: h00 * p[1] + h10 * h * m0[0] + h01 * q[1] + h11 * h * m1[0],
        y: h00 * p[2] + h10 * h * m0[1] + h01 * q[2] + h11 * h * m1[1],
      };
    }
  }
  const l = K[K.length - 1];
  return {x: l[1], y: l[2]};
}

/* ---------------- grid ---------------- */
export const GRID_CHANGES: {f: number; cols: number; rows: number}[] = [
  {f: 0, cols: 8, rows: 2},
  {f: 965, cols: 8, rows: 3},
  {f: 1000, cols: 9, rows: 3},
  {f: 1035, cols: 9, rows: 2},
  {f: 1070, cols: 8, rows: 2},
];
export function gridInfo(f: number) {
  let i = 0;
  for (let k = 0; k < GRID_CHANGES.length; k++) if (f >= GRID_CHANGES[k].f) i = k;
  const cur = GRID_CHANGES[i];
  const prev = GRID_CHANGES[Math.max(0, i - 1)];
  const t = i === 0 ? 1 : easeOut((f - cur.f) / 14);
  return {cols: cur.cols, rows: cur.rows, pc: prev.cols, pr: prev.rows, t, since: f - cur.f, changed: i > 0};
}
const lerp = (a: number, b: number, t: number) => a + (b - a) * t;
export function edge(i: number, n: number, pn: number, t: number) {
  return lerp(Math.min(i, pn) / pn, Math.min(i, n) / n, t);
}
export function cellAt(x: number, y: number, g: Grid) {
  return {
    c: clamp(Math.floor(x / (DW / g.cols)), 0, g.cols - 1),
    r: clamp(Math.floor((y - BAR) / ((DH - BAR) / g.rows)), 0, g.rows - 1),
  };
}
export function tileRect(s: Span, g: Grid = BASE, inset = 4): Rect {
  const cw = DW / g.cols, rh = (DH - BAR) / g.rows;
  return {
    x: s.c0 * cw + inset, y: BAR + s.r0 * rh + inset,
    w: (s.c1 - s.c0 + 1) * cw - inset * 2, h: (s.r1 - s.r0 + 1) * rh - inset * 2,
  };
}

/* ---------------- windows & drags ---------------- */
export type Kind = 'chat' | 'notes' | 'editor' | 'browser' | 'photos' | 'terminal';
export const WINDOWS: {id: Kind; title: string; color: string; rect: Rect}[] = [
  {id: 'notes', title: 'Notes', color: '#e6b422', rect: {x: 20, y: 290, w: 260, h: 190}},
  {id: 'chat', title: 'Chat', color: '#7c5cff', rect: {x: 140, y: 80, w: 240, h: 380}},
  {id: 'editor', title: 'editor.tsx', color: '#2f81f7', rect: {x: 360, y: 60, w: 600, h: 340}},
  {id: 'browser', title: 'Browser', color: '#ff6b6b', rect: {x: 1240, y: 70, w: 480, h: 330}},
  {id: 'photos', title: 'Photos', color: '#22c55e', rect: {x: 1180, y: 70, w: 300, h: 320}},
  {id: 'terminal', title: 'Terminal', color: '#9aa4b2', rect: {x: 560, y: 230, w: 460, h: 240}},
];

export type Drag = {win: Kind; down: number; up: number; alt: [number, number]; shift?: [number, number]; target?: Span};
export const DRAGS: Drag[] = [
  {win: 'terminal', down: 220, up: 345, alt: [252, 365], target: {c0: 5, c1: 5, r0: 1, r1: 1}},
  {win: 'photos', down: 400, up: 440, alt: [412, 452], target: {c0: 5, c1: 5, r0: 0, r1: 0}},
  {win: 'chat', down: 490, up: 535, alt: [500, 545], target: {c0: 0, c1: 0, r0: 0, r1: 0}},
  {win: 'notes', down: 580, up: 625, alt: [590, 635], target: {c0: 0, c1: 0, r0: 1, r1: 1}},
  {win: 'editor', down: 670, up: 790, alt: [680, 805], shift: [706, 805], target: {c0: 1, c1: 4, r0: 0, r1: 1}},
  {win: 'browser', down: 835, up: 900, alt: [845, 872]},
  {win: 'browser', down: 930, up: 1132, alt: [940, 1148], shift: [1086, 1148], target: {c0: 6, c1: 7, r0: 0, r1: 1}},
];
const snaps = (d: Drag) => !!d.target && d.alt[0] <= d.up && d.up < d.alt[1];

export function winState(id: Kind, f: number, fps = FPS) {
  const w = WINDOWS.find((x) => x.id === id)!;
  let rect = w.rect;
  let touch = -1000 + WINDOWS.indexOf(w);
  let dragging = false;
  let glow = 0;
  for (const d of DRAGS.filter((x) => x.win === id)) {
    if (f < d.down) break;
    touch = d.down;
    const g = cursorAt(d.down);
    const off = {x: g.x - rect.x, y: g.y - rect.y};
    if (f < d.up) {
      const c = cursorAt(f);
      rect = {x: c.x - off.x, y: c.y - off.y, w: rect.w, h: rect.h};
      dragging = true;
      break;
    }
    const c = cursorAt(d.up);
    const drop = {x: c.x - off.x, y: c.y - off.y, w: rect.w, h: rect.h};
    const end = snaps(d) ? tileRect(d.target!) : drop;
    const s = spring({frame: f - d.up, fps, config: {damping: 15, stiffness: 150, mass: 0.8}});
    rect = {
      x: lerp(drop.x, end.x, s), y: lerp(drop.y, end.y, s),
      w: lerp(drop.w, end.w, s), h: lerp(drop.h, end.h, s),
    };
    if (snaps(d)) glow = clamp(1 - (f - d.up) / 30, 0, 1);
    if (f < d.up + 40) break; // still settling; later drags start after this anyway
    rect = end;
  }
  return {rect, dragging, glow, touch};
}

/* ---------------- keys ---------------- */
const press = (iv: [number, number][], f: number) => {
  let v = 0;
  for (const [s, e] of iv) {
    const a = clamp((f - s) / 3, 0, 1) * clamp(1 - (f - e) / 4, 0, 1);
    v = Math.max(v, a);
  }
  return v;
};
export const KEYS = {
  alt: DRAGS.map((d) => d.alt),
  shift: DRAGS.filter((d) => d.shift).map((d) => d.shift!),
  a: [[965, 979]] as [number, number][],
  z: [[1035, 1049]] as [number, number][],
  c: [[1000, 1014]] as [number, number][],
  x: [[1070, 1084]] as [number, number][],
  mouse: DRAGS.map((d) => [d.down, d.up] as [number, number]),
};
export const keyAmt = (k: keyof typeof KEYS, f: number) => press(KEYS[k] as [number, number][], f);

/* ---------------- captions ---------------- */
export const CAPTIONS = [
  {s: 0, e: 62, t: 'Your ultrawide. [Total chaos.]'},
  {s: 178, e: 248, t: 'Drag any window by its [title bar].'},
  {s: 250, e: 296, t: 'Hold [Alt]. The grid appears.'},
  {s: 296, e: 344, t: 'Slide across cells. The [highlight] follows.'},
  {s: 344, e: 398, t: 'Release. It [snaps] to the cell.'},
  {s: 398, e: 640, t: 'Tall, square, wide. Every window finds its [tile].'},
  {s: 640, e: 704, t: 'Need more room? Add [Shift].'},
  {s: 704, e: 826, t: '[Alt + Shift]: span columns and rows.'},
  {s: 826, e: 926, t: 'Release Alt before dropping? [Normal move.]'},
  {s: 926, e: 962, t: 'Tweak the grid [mid-drag].'},
  {s: 962, e: 1086, t: '[A / Z] rows   [C / X] columns'},
  {s: 1086, e: 1160, t: 'Then span it. [Snap.]'},
  {s: 1162, e: 1330, t: 'Every display keeps [its own grid].'},
];
