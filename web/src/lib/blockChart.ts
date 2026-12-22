// Solid blocks for the analytics charts: a front, a lit top and a shaded side, all flat brand colours.
// The front face alone carries the value, so the depth never changes what a bar says.
export const BLOCK = {
  breakdown: { front: '#F04E37', top: '#F6907F', side: '#B93524' },
  other: { front: '#64748B', top: '#9AA6B6', side: '#475569' },
} as const

export type Face = { front: string; top: string; side: string }
type Point = [number, number]

/** The three faces of a block standing on `bottom`. `lid` is off when another block sits on top of it. */
export function blockFaces(x: number, top: number, width: number, bottom: number, depth: number, lid = true): { key: keyof Face; points: Point[] }[] {
  const right = x + width
  const faces: { key: keyof Face; points: Point[] }[] = [
    { key: 'side', points: [[right, top], [right + depth, top - depth], [right + depth, bottom - depth], [right, bottom]] },
    { key: 'front', points: [[x, top], [right, top], [right, bottom], [x, bottom]] },
  ]
  if (lid) faces.push({ key: 'top', points: [[x, top], [x + depth, top - depth], [right + depth, top - depth], [right, top]] })
  return faces
}
