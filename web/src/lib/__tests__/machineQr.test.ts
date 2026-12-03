import { describe, expect, it } from 'vitest'
import { machineQrDataUrl, machineQrPayload } from '../machineQr'

describe('machineQr', () => {
  it('formats canonical CMMS:MACHINE:<code> payload', () => {
    expect(machineQrPayload('DR01')).toBe('CMMS:MACHINE:DR01')
    expect(machineQrPayload('  EX02  ')).toBe('CMMS:MACHINE:EX02')
  })

  it('generates a valid client-side PNG data URL', async () => {
    const url = await machineQrDataUrl('DR01')
    expect(url.startsWith('data:image/png;base64,')).toBe(true)
    const b64 = url.slice('data:image/png;base64,'.length)
    const bytes = Buffer.from(b64, 'base64')
    // Verify PNG signature: 89 50 4E 47 0D 0A 1A 0A
    expect(bytes.subarray(0, 8).toString('hex')).toBe('89504e470d0a1a0a')
    expect(bytes.length).toBeGreaterThan(200)
  })
})
