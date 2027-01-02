// The app's own font, put inside the PDF so that Arabic reads the same on every computer.
import bold from '../assets/fonts/Cairo-Bold.ttf?url'
import regular from '../assets/fonts/Cairo-Regular.ttf?url'

let fonts: Promise<{ regular: Uint8Array; bold: Uint8Array }> | null = null
async function read(url: string): Promise<Uint8Array> {
  const answer = await fetch(url)
  if (!answer.ok) throw new Error(`font ${answer.status}`)
  return new Uint8Array(await answer.arrayBuffer())
}
export function reportFonts() {
  fonts ??= Promise.all([read(regular), read(bold)]).then(([r, b]) => ({ regular: r!, bold: b! })).catch((e: unknown) => { fonts = null; throw e })
  return fonts
}
