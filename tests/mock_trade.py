# Mock of GGG's PoE2 trade API for testing: search + fetch, X-Rate-Limit headers, 429 when over the limit.
import json, time, sys, http.server, urllib.parse
LOG = open('/tmp/mock_trade.log', 'a')
hits = {'search': [], 'fetch': []}
LAST = {'cat': ''}
RARE = {
 'accessory.ring': ('Sapphire Ring', ['+20% to [Cold|Cold] [Resistances|Resistance]'], [['+30% to [Fire|Fire] [Resistances|Resistance]', '+25% to [Lightning|Lightning] [Resistances|Resistance]', '+45 to maximum [Life|Life]'], ['Adds 5 to 9 [Physical|Physical] Damage to Attacks', '+12% to [Fire|Fire] [Resistances|Resistance]'], ['+10% to all [ElementalDamage|Elemental] [Resistances|Resistances]', '+30 to maximum Mana']]),
 'armour.helmet': ('Soldier Greathelm', [], [['+60 to [Armour|Armour]', '+50 to maximum [Life|Life]', '+28% to [Cold|Cold] [Resistances|Resistance]', '+22% to [Lightning|Lightning] [Resistances|Resistance]'], ['+15% to [Fire|Fire] [Resistances|Resistance]', '+20 to maximum [Life|Life]']]),
}
LIMITS = {'search': (5, 10, 60), 'fetch': (12, 4, 10)}   # requests : window s : timeout s
ZERO_FIRST = {'n': 0}
class H(http.server.BaseHTTPRequestHandler):
    def _limit(self, kind):
        now = time.time()
        hits[kind] = [t for t in hits[kind] if now - t < LIMITS[kind][1]]
        hits[kind].append(now)
        mx, win, to = LIMITS[kind]
        st = len(hits[kind])
        pol = 'trade-search-request-limit' if kind == 'search' else 'trade-fetch-request-limit'
        hdr = {'X-Rate-Limit-Policy': pol, 'X-Rate-Limit-Rules': 'Ip',
               'X-Rate-Limit-Ip': f'{mx}:{win}:{to}', 'X-Rate-Limit-Ip-State': f'{st}:{win}:{to if st > mx else 0}'}
        return hdr, st > mx
    def _send(self, code, obj, hdr):
        b = json.dumps(obj).encode()
        self.send_response(code)
        for k, v in hdr.items(): self.send_header(k, v)
        if code == 429: self.send_header('Retry-After', '60')
        self.send_header('Content-Type', 'application/json'); self.send_header('Content-Length', str(len(b)))
        self.end_headers(); self.wfile.write(b)
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get('Content-Length', 0))).decode()
        LOG.write(f'SEARCH {self.path} UA={self.headers.get("User-Agent")} CT={self.headers.get("Content-Type")}\n{body}\n'); LOG.flush()
        hdr, over = self._limit('search')
        if over: return self._send(429, {'error': {'code': 3, 'message': 'Rate limit exceeded'}}, hdr)
        q = json.loads(body)
        if sys.argv[1:] == ['complex'] and any(g.get('type') == 'weight' for g in q['query'].get('stats', [])):
            return self._send(400, {'error': {'code': 2, 'message': 'Query is too complex. Please reduce the amount of filters used. Logging in will increase this limit.'}}, hdr)
        stats = q['query'].get('stats', [])
        need = stats[0]['value']['min'] if stats and stats[0].get('type') == 'count' else 0
        total = 0 if need >= 4 and sys.argv[1:] == ['strict'] else 37
        cat = (((q['query'].get('filters') or {}).get('type_filters') or {}).get('filters') or {}).get('category', {}).get('option', '')
        LAST['cat'] = cat
        self._send(200, {'id': 'Ab3xYz9', 'complexity': 9, 'result': [f'hash{i}' for i in range(min(total, 100))], 'total': total}, hdr)
    def do_GET(self):
        LOG.write(f'FETCH {self.path}\n'); LOG.flush()
        hdr, over = self._limit('fetch')
        if over: return self._send(429, {'error': {'code': 3, 'message': 'Rate limit exceeded'}}, hdr)
        ids = urllib.parse.urlparse(self.path).path.split('/')[-1].split(',')
        prices = [(1, 'exalted'), (1, 'exalted'), (2, 'exalted'), (2, 'exalted'), (3, 'exalted'), (5, 'exalted'), (8, 'exalted'), (1, 'divine'), (1.5, 'divine'), (3, 'divine')]
        res = []
        for i, h in enumerate(ids):
            a, c = prices[i % len(prices)]
            res.append({'id': h, 'listing': {'method': 'psapi', 'indexed': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(time.time() - 3600 * (i + 1))),
                        'account': {'name': f'Seller{i}#1234', 'online': {'league': 'Conquerors of Wraeclast'}},
                        'price': {'type': '~price', 'amount': a, 'currency': c},
                        'whisper': f'@Seller{i} Hi, I would like to buy your item listed for {a} {c}'},
                        'item': mock_item(i)})
        self._send(200, {'result': res}, hdr)
    def log_message(self, *a): pass
def mock_item(i):
    base, impl, sets = RARE.get(LAST['cat'], ('Ruby Ring', [], [['+20% to [Fire|Fire] [Resistances|Resistance]']]))
    it = {'ilvl': 30 + i, 'name': f'Doom Loop {i}', 'typeLine': base, 'baseType': base, 'rarity': 'Rare', 'frameType': 2,
          'requirements': [{'name': '[Level|Level]', 'values': [['20', 0]]}], 'implicitMods': impl, 'explicitMods': sets[i % len(sets)]}
    if base == 'Soldier Greathelm': it['properties'] = [{'name': '[Quality|Quality]', 'values': [['+10%', 1]]}, {'name': '[Armour|Armour]', 'values': [['150', 1]]}]
    return it
http.server.ThreadingHTTPServer(('127.0.0.1', 8765), H).serve_forever()
