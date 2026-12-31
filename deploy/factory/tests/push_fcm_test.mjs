// The phone sender against a stand-in for Google.
//   node --experimental-strip-types deploy/factory/tests/push_fcm_test.mjs
import assert from 'node:assert/strict'
import { generateKeyPairSync, verify } from 'node:crypto'
import { createServer } from 'node:http'
import { accessToken, sendAll } from '../../../supabase/functions/push/fcm.ts'

const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } })
const account = { project_id: 'test-project', client_email: 'sender@test-project.invalid', private_key: privateKey }
const hits = []
let flaky = 0

const server = createServer((req, res) => {
  let body = ''
  req.on('data', (c) => (body += c))
  req.on('end', () => {
    const reply = (status, data) => { res.writeHead(status, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(data)) }
    if (req.url === '/token') {
      const jwt = new URLSearchParams(body).get('assertion').split('.')
      const good = verify('RSA-SHA256', Buffer.from(`${jwt[0]}.${jwt[1]}`), publicKey, Buffer.from(jwt[2], 'base64url'))
      return good ? reply(200, { access_token: 'bearer-1' }) : reply(400, { error: 'invalid_grant' })
    }
    const { message } = JSON.parse(body)
    hits.push({ token: message.token, message, auth: req.headers.authorization })
    if (message.token === 'gone') return reply(404, { error: { status: 'NOT_FOUND', details: [{ errorCode: 'UNREGISTERED' }] } })
    if (message.token === 'flaky' && flaky++ < 2) return reply(503, {})
    if (message.token === 'down') return reply(500, {})
    reply(200, { name: 'ok' })
  })
})
await new Promise((r) => server.listen(0, '127.0.0.1', r))
const base = `http://127.0.0.1:${server.address().port}`
const urls = { token: `${base}/token`, send: () => `${base}/send` }

const item = (id, tokens) => ({ id, kind: 'new_order', work_order_id: 'wo', title: 'DR01 · machine', body: 'fault', tokens })
const out = await sendAll(account, [item('a', ['good', 'gone']), item('b', ['flaky']), item('c', ['down']), item('d', []), item('e', ['gone'])], urls, 1)
assert.deepEqual(out.sent.sort(), ['a', 'b', 'd', 'e'], 'done: sent, nobody signed in, or no address alive')
assert.deepEqual(out.dead, ['gone', 'gone'])
assert.match(out.error, /^500/)
assert.equal(hits.filter((h) => h.token === 'flaky').length, 3, 'a busy server is tried three times')
assert.equal(hits.filter((h) => h.token === 'down').length, 3)
const sent = hits.find((h) => h.token === 'good')
assert.equal(sent.auth, 'Bearer bearer-1')
assert.equal(sent.message.notification.title, 'بلاغ جديد · DR01 · machine')
assert.equal(sent.message.data.work_order_id, 'wo')
assert.equal(sent.message.android.priority, 'HIGH')
await assert.rejects(accessToken({ ...account, private_key: generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } }).privateKey }, urls), /Google refused the key/)
server.close()
console.log('push sender: all checks passed')
