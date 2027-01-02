/** Looking at the drawing: moving, zooming, and turning it round for right-to-left. The stored x grows in reading direction; only the screen knows left from right. */
import type { Box, Point } from './size';

export type View = { x: number; y: number; k: number };       // screen = drawing × k + (x, y)
export const MIN = 0.2, MAX = 1.75;
export const mirror = (p: Point, rtl: boolean): Point => (rtl ? { x: -p.x || 0, y: p.y } : p);
export const mirrorBox = <B extends Box>(box: B, rtl: boolean): B => (rtl ? { ...box, x: -(box.x + box.w) || 0 } : box);
export const toDrawing = (view: View, screen: Point, rtl: boolean): Point => mirror({ x: (screen.x - view.x) / view.k, y: (screen.y - view.y) / view.k }, rtl);
export const toScreen = (view: View, p: Point, rtl: boolean): Point => { const m = mirror(p, rtl); return { x: m.x * view.k + view.x, y: m.y * view.k + view.y }; };
export const limit = (k: number) => Math.min(MAX, Math.max(MIN, k));
/** Zooms while the point under the pointer stays where it is. */
export function zoomAt(view: View, k: number, at: Point): View { const next = limit(k), share = next / view.k; return { k: next, x: at.x - (at.x - view.x) * share, y: at.y - (at.y - view.y) * share }; }
/** Everything in sight, never larger than life. A tall flow starts at its top instead of shrinking until nobody can read it. */
export function fit(all: Box, screen: { w: number; h: number }, rtl: boolean, { pad = 40, least = MIN }: { pad?: number; least?: number } = {}): View {
  const box = mirrorBox(all, rtl), k = Math.max(least, limit(Math.min(1, (screen.w - pad * 2) / Math.max(1, box.w), (screen.h - pad * 2) / Math.max(1, box.h)))), tall = box.h * k > screen.h - pad * 2;
  return { k, x: screen.w / 2 - (box.x + box.w / 2) * k, y: tall ? pad - box.y * k : screen.h / 2 - (box.y + box.h / 2) * k };
}
/** Moves just enough to bring a card into sight. */
export function reveal(view: View, card: Box, screen: { w: number; h: number }, rtl: boolean, pad = 48): View {
  const box = mirrorBox(card, rtl), left = box.x * view.k + view.x, top = box.y * view.k + view.y, w = box.w * view.k, h = box.h * view.k;
  const need = (from: number, size: number, room: number) => (size + pad * 2 > room ? room / 2 - (from + size / 2) : from < pad ? pad - from : from + size > room - pad ? room - pad - from - size : 0);
  const dx = need(left, w, screen.w), dy = need(top, h, screen.h);
  return dx || dy ? { ...view, x: view.x + dx, y: view.y + dy } : view;
}
/** A mouse wheel turns in whole steps and zooms; two fingers on a touchpad move the drawing, and a pinch arrives as a wheel with Ctrl. */
export const wheelMeans = (e: Pick<WheelEvent, 'ctrlKey' | 'metaKey' | 'deltaMode' | 'deltaX' | 'deltaY'>): 'zoom' | 'move' =>
  (e.ctrlKey || e.metaKey || e.deltaMode !== 0 || (e.deltaX === 0 && Math.abs(e.deltaY) >= 100 && Number.isInteger(e.deltaY)) ? 'zoom' : 'move');
export const wheelZoom = (deltaY: number, deltaMode: number) => Math.exp(-Math.sign(deltaY) * Math.min(0.22, Math.abs(deltaY * (deltaMode ? 24 : 1)) * 0.0022));
