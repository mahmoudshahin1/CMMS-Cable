// Storage copy: Supabase Cloud -> local self-hosted Storage API.
// No dependencies (Node 22 fetch). GET only on the source.
import { readFileSync, writeFileSync } from 'node:fs'

const [listPath, reportPath] = process.argv.slice(2)
const src = process.env.SOURCE_URL.replace(/\/$/, '')
const srcKey = process.env.SOURCE_SERVICE_ROLE_KEY
const dst = process.env.TARGET_URL.replace(/\/$/, '')
const dstKey = process.env.TARGET_KEY
const auth = (k) => ({ apikey: k, Authorization: `Bearer ${k}` })
const enc = (p) => p.split('/').map(encodeURIComponent).join('/')

const rows = readFileSync(listPath, 'utf8').split('\n').filter(Boolean).map((l) => {
  const [bucket, name, size, mime] = l.split('\t')
  return { bucket, name, size: Number(size), mime }
})

// Make sure buckets exist locally (bucket rows are normally imported by SQL).
for (const bucket of new Set(rows.map((r) => r.bucket))) {
  const r = await fetch(`${dst}/storage/v1/bucket/${bucket}`, { headers: auth(dstKey) })
  if (r.status !== 200) throw new Error(`bucket ${bucket} missing locally (import-cloud.sh first)`)
}

const report = ['bucket\tname\tsize\tstatus']
let ok = 0, skipped = 0, failed = 0
for (const o of rows) {
  try {
    const head = await fetch(`${dst}/storage/v1/object/info/${o.bucket}/${enc(o.name)}`, { headers: auth(dstKey) })
    if (head.ok) {
      const info = await head.json().catch(() => ({}))
      if (Number(info.size ?? info.metadata?.size) === o.size) { skipped++; report.push(`${o.bucket}\t${o.name}\t${o.size}\tSKIP_EXISTS`); continue }
    }
    const get = await fetch(`${src}/storage/v1/object/${o.bucket}/${enc(o.name)}`, { headers: auth(srcKey) })
    if (!get.ok) throw new Error(`download ${get.status}`)
    const body = Buffer.from(await get.arrayBuffer())
    if (o.size && body.length !== o.size) throw new Error(`size ${body.length} != ${o.size}`)
    const put = await fetch(`${dst}/storage/v1/object/${o.bucket}/${enc(o.name)}`, {
      method: 'POST',
      headers: { ...auth(dstKey), 'Content-Type': o.mime, 'x-upsert': 'true' },
      body,
    })
    if (!put.ok) throw new Error(`upload ${put.status} ${await put.text()}`)
    ok++; report.push(`${o.bucket}\t${o.name}\t${o.size}\tCOPIED`)
  } catch (e) {
    failed++; report.push(`${o.bucket}\t${o.name}\t${o.size}\tFAILED ${e.message}`)
  }
}
writeFileSync(reportPath, report.join('\n') + '\n')
console.log(`storage: copied ${ok}, skipped ${skipped}, failed ${failed} (report: ${reportPath})`)
process.exit(failed ? 1 : 0)
