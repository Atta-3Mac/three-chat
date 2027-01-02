// شات التلاتة — مكان جانبي منفصل عن نواة 3Mac، يتحذف بضغطة واحدة.
import http from 'node:http';
import fs from 'node:fs';
const PORT = process.env.PORT || 8080;
const DATA = process.env.DATA_FILE || './messages.json';
const TOKEN = process.env.THREE_CHAT_TOKEN || '';
let messages = [];
try { messages = JSON.parse(fs.readFileSync(DATA, 'utf8')); } catch {}
let seq = messages.length ? messages[messages.length-1].seq : 0;
const waiters = new Set();
const save = () => { try { fs.writeFileSync(DATA, JSON.stringify(messages.slice(-500))); } catch {} };
export function addMessage(from, text) {
  const m = { seq: ++seq, from, text: String(text).slice(0, 4000), at: Date.now() };
  messages.push(m); save(); for (const w of [...waiters]) w(); return m;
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
      if (!['mahmoud','muse','agent'].includes(from) || !text) return json(400,{ok:false,error:'bad message'});
      return json(200, {ok:true, message: addMessage(from, text)});
    } catch { return json(400,{ok:false,error:'bad json'}); }
  }
  return json(404, {ok:false, error:'not found'});
});
if (import.meta.url === `file://${process.argv[1]}`) server.listen(PORT, () => console.log('three-chat on', PORT));
export default server;
