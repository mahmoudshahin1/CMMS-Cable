/** Undo and redo. Changes with the same tag (typing in one box, dragging one card) count as one step. */
export type History<T> = { past: T[]; now: T; future: T[]; tag: string | null };
const DEPTH = 100;
export const begin = <T>(now: T): History<T> => ({ past: [], now, future: [], tag: null });
export const commit = <T>(h: History<T>, now: T, tag: string | null = null): History<T> =>
  (now === h.now ? h : tag !== null && tag === h.tag ? { ...h, now, future: [] } : { past: [...h.past.slice(1 - DEPTH), h.now], now, future: [], tag });
export const undo = <T>(h: History<T>): History<T> => (h.past.length ? { past: h.past.slice(0, -1), now: h.past.at(-1)!, future: [h.now, ...h.future], tag: null } : h);
export const redo = <T>(h: History<T>): History<T> => (h.future.length ? { past: [...h.past, h.now], now: h.future[0]!, future: h.future.slice(1), tag: null } : h);
