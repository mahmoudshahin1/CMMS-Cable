import QRCode from 'qrcode'

export function machineQrPayload(code: string): string {
  return `CMMS:MACHINE:${code.trim()}`
}

export async function machineQrDataUrl(code: string): Promise<string> {
  return QRCode.toDataURL(machineQrPayload(code), {
    errorCorrectionLevel: 'M',
    width: 256,
    margin: 1,
  })
}
