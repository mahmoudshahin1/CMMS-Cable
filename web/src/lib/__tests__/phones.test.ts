import { describe, expect, it } from 'vitest'
import { parseNumbers } from '../phones'

describe('parseNumbers', () => {
  it('reads one number per line or comma, and drops blanks', () => {
    expect(parseNumbers('0100 000 0001\n\n0100 000 0002, 0100 000 0003،')).toEqual(['0100 000 0001', '0100 000 0002', '0100 000 0003'])
    expect(parseNumbers('  ')).toEqual([])
  })
})
