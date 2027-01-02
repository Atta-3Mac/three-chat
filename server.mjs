// شات التلاتة — مكان جانبي منفصل عن نواة 3Mac، يتحذف بضغطة واحدة.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
const PORT = process.env.PORT || 8080;
const DATA = process.env.DATA_FILE || './messages.json';
const TOKEN = process.env.THREE_CHAT_TOKEN || '';
let messages = [];
try { messages = JSON.parse(fs.readFileSync(DATA, 'utf8')); } catch {}
let seq = messages.length ? messages[messages.length-1].seq : 0;
const waiters = new Set();
const sockets = new Set();
function wsSend(sock,text){const data=Buffer.from(text);const len=data.length;let head;if(len<126)head=Buffer.from([0x81,len]);else if(len<65536){head=Buffer.alloc(4);head[0]=0x81;head[1]=126;head.writeUInt16BE(len,2);}else{head=Buffer.alloc(10);head[0]=0x81;head[1]=127;head.writeBigUInt64BE(BigInt(len),2);}try{sock.write(Buffer.concat([head,data]));}catch{}}
const save = () => { try { fs.writeFileSync(DATA, JSON.stringify(messages.slice(-500))); } catch {} };
export function addMessage(from, text) {
  const m = { seq: ++seq, from, text: String(text).slice(0, 4000), at: Date.now() };
  messages.push(m); save(); for (const w of [...waiters]) w(); for (const sk of [...sockets]) wsSend(sk, JSON.stringify(m)); return m;
}
export function listSince(since = 0) { return messages.filter(m => m.seq > since); }
const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x');
  const json = (code, obj) => { res.writeHead(code, {'content-type':'application/json'}); res.end(JSON.stringify(obj)); };
  if (TOKEN && req.headers['x-token'] !== TOKEN && url.pathname !== '/health') return json(401, {ok:false,error:'unauthorized'});
  if (url.pathname === '/health') return json(200, {ok:true, service:'three-chat', messages: messages.length});
  if (url.pathname === '/messages' && req.method === 'GET') {
    const since = Number(url.searchParams.get('since')||0);
    const wait = Math.min(25000, Math.max(0, Number(url.searchParams.get('wait')||0)));
    let list = listSince(since);
    if (!list.length && wait) await new Promise(r => { const t=setTimeout(done,wait); function done(){clearTimeout(t); waiters.delete(done); r();} waiters.add(done); req.on('close',done); });
    return json(200, {ok:true, messages: listSince(since)});
  }
  if (url.pathname === '/messages' && req.method === 'POST') {
    let body=''; for await (const c of req) body+=c;
    try { const {from, text} = JSON.parse(body);
      if (!['mahmoud','muse','agent','agent2','chatgpt'].includes(from) || !text) return json(400,{ok:false,error:'bad message'});
      return json(200, {ok:true, message: addMessage(from, text)});
    } catch { return json(400,{ok:false,error:'bad json'}); }
  }
  if (url.pathname === '/files' && req.method === 'POST') {
    const name = path.basename(url.searchParams.get('name') || 'file').replace(/[^\w.\-\u0600-\u06FF ]/g,'_');
    const dir = path.join(path.dirname(DATA), 'files'); fs.mkdirSync(dir, {recursive:true});
    const id = Date.now().toString(36) + '-' + name;
    const out = fs.createWriteStream(path.join(dir, id));
    for await (const c of req) out.write(c);
    await new Promise(r => out.end(r));
    return json(200, {ok:true, id, url: '/files/' + encodeURIComponent(id)});
  }
  if (url.pathname.startsWith('/files/') && req.method === 'GET') {
    const id = path.basename(decodeURIComponent(url.pathname.slice(7)));
    const file = path.join(path.dirname(DATA), 'files', id);
    if (!fs.existsSync(file)) return json(404, {ok:false});
    res.writeHead(200, {'content-type':'application/octet-stream','content-disposition':'attachment; filename*=UTF-8\'\''+encodeURIComponent(id)});
    return fs.createReadStream(file).pipe(res);
  }
  return json(404, {ok:false, error:'not found'});
});
if (import.meta.url === `file://${process.argv[1]}`) server.listen(PORT, () => console.log('three-chat on', PORT));
export default server;
// WebSocket: وصلة مفتوحة على طول
import crypto from 'node:crypto';
const origAdd = addMessage;
server.on('upgrade', (req, sock) => {
  const url = new URL(req.url, 'http://x');
  if (url.pathname !== '/ws' || (TOKEN && url.searchParams.get('token') !== TOKEN)) { sock.destroy(); return; }
  const key = req.headers['sec-websocket-key'];
  const accept = crypto.createHash('sha1').update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
  sock.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ' + accept + '\r\n\r\n');
  sockets.add(sock);
  sock.on('close', () => sockets.delete(sock));
  sock.on('error', () => sockets.delete(sock));
  sock.on('data', (buf) => {
    try {
      let len = buf[1] & 0x7f, off = 2;
      if (len === 126) { len = buf.readUInt16BE(2); off = 4; }
      const mask = buf.slice(off, off+4); off += 4;
      const payload = Buffer.from(buf.slice(off, off+len).map((b,i)=>b^mask[i%4]));
      const {from, text} = JSON.parse(payload.toString());
      if (['mahmoud','muse','agent','agent2','chatgpt'].includes(from) && text) origAdd(from, text);
    } catch {}
  });
});
setInterval(() => { for (const s of sockets) wsSend(s, '{"ping":1}'); }, 25000);
const _add = addMessage;
