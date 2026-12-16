// Where the phone's close-up of the window looks (PhoneStage.astro), shared with the script that takes its pictures
// (scripts/phone-pictures.mjs), which keeps only what these views ever show. Sizes are design px: a 358 × 330 frame over
// the 1280 × 800 window.
export const players = ['toolbar', 'bar', 'sidebar'] as const;
export const frame = { w: 358, h: 330 };
export const win = { w: 1280, h: 800 };
/** The window's translate x, y and scale for each player. */
const views = [[-438.2, 10.9, 0.7783], [-176.4, -194.3, 0.6393], [11.4, -335.2, 0.8136]];

/** The window's [x, y, scale] at p: 0 to 2 for the three players, anything between while it moves. */
export function camera(p: number) {
  const i = Math.min(1, Math.floor(p)), f = p - i, cx = frame.w / 2, cy = frame.h / 2;
  const mix = (a: number, b: number) => a + (b - a) * f;
  const [a, b] = [views[i], views[i + 1]].map(([x, y, s]) => ({ x: (cx - x) / s, y: (cy - y) / s, s }));
  // It pulls back a little on the way, so you see it is one window.
  const s = mix(a.s, b.s) * (1 - 0.2 * Math.sin(Math.PI * f));
  return [cx - mix(a.x, b.x) * s, cy - mix(a.y, b.y) * s, s];
}
