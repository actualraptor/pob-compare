"""TEST ONLY: convert PoB's LuaJIT-fork syntax (+=, ?., continue) to stock Lua so lupa can run it."""
import re, sys, pathlib

def tokenize(s):
    i, n = 0, len(s); toks = []
    while i < n:
        c = s[i]
        if c in ' \t\r\n':
            j = i
            while j < n and s[j] in ' \t\r\n': j += 1
            toks.append(('ws', s[i:j])); i = j; continue
        if s.startswith('--', i):
            m = re.match(r'--\[(=*)\[', s[i:])
            if m:
                end = s.find(']' + m.group(1) + ']', i)
                j = n if end < 0 else end + len(m.group(1)) + 2
            else:
                j = s.find('\n', i); j = n if j < 0 else j
            toks.append(('com', s[i:j])); i = j; continue
        m = re.match(r'\[(=*)\[', s[i:])
        if m:
            end = s.find(']' + m.group(1) + ']', i)
            j = end + len(m.group(1)) + 2
            toks.append(('str', s[i:j])); i = j; continue
        if c in '"\'':
            j = i + 1
            while s[j] != c:
                j += 2 if s[j] == '\\' else 1
            toks.append(('str', s[i:j+1])); i = j + 1; continue
        m = re.match(r'[A-Za-z_]\w*', s[i:])
        if m: toks.append(('name', m.group())); i += len(m.group()); continue
        m = re.match(r'0[xX][0-9a-fA-F]+|\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+', s[i:])
        if m: toks.append(('num', m.group())); i += len(m.group()); continue
        for op in ('...', '..=', '..', '==', '~=', '<=', '>=', '+=', '-=', '*=', '/=', '::', '?.'):
            if s.startswith(op, i): toks.append(('op', op)); i += len(op); break
        else:
            toks.append(('op', c)); i += 1
    return toks

def fix_continue(toks):
    stack = []  # entries: [kind, index_of_end_or_None, needs_label, id]
    pending_loop = []
    out = list(toks); lid = 0
    prev = None
    prevtok = None
    for k, (t, v) in enumerate(toks):
        if t in ('ws', 'com'): continue
        before, prevtok = prevtok, v
        if t != 'name': continue
        if before in ('goto', '::', '.', ':'): continue
        if v in ('for', 'while'):
            pending_loop.append(True)
        elif v == 'do':
            stack.append(['loop' if pending_loop and pending_loop.pop() else 'do', False, None])
        elif v in ('function',):
            stack.append(['function', False, None])
        elif v == 'then' and stack and False:
            pass
        elif v == 'if':
            stack.append(['if', False, None])
        elif v == 'repeat':
            stack.append(['repeat', False, None])
        elif v == 'end':
            b = stack.pop()
            if b[0] == 'loop' and b[1]:
                out[k] = ('name', f'::{b[2]}:: end')
        elif v == 'until':
            b = stack.pop()
            if b[1]: out[k] = ('name', f'::{b[2]}:: until')
        elif v == 'continue':
            for b in reversed(stack):
                if b[0] in ('loop', 'repeat'):
                    if not b[1]: lid += 1; b[1] = True; b[2] = f'__continue{lid}'
                    out[k] = ('name', f'goto {b[2]}'); break
                if b[0] == 'function': raise SystemExit('continue outside loop')
    return out

def convert(src):
    toks = fix_continue(tokenize(src))
    s = ''.join(v for _, v in toks)
    # compound assignment and optional chaining on the token-joined text (strings untouched by these patterns in PoB)
    pat = re.compile(r'(?<![%\w.])([A-Za-z_][\w.]*(?:\[[^\]]+\])*)\s*(\+|-|\*|/|\.\.)=(?!=)\s*(.+?)(?=\s+(?:end|elseif|else|then)\b|\s*;|\s*(?:--.*)?$)', re.M)
    s = pat.sub(lambda m: f'{m.group(1)} = {m.group(1)} {m.group(2)} ({m.group(3)})', s)
    br = r'\[(?:[^\[\]]|\[[^\[\]]*\])*\]'
    prim = rf'(?:\([^()]*\)|[A-Za-z_]\w*)(?:\.[A-Za-z_]\w*|{br})*'
    opt = re.compile(rf'(?<![\w.])({prim})\?\.({br}|[A-Za-z_]\w*)')
    for _ in range(10):
        s2 = opt.sub(lambda m: f'({m.group(1)} and {m.group(1)}{m.group(2) if m.group(2).startswith("[") else "." + m.group(2)})', s)
        if s2 == s: break
        s = s2
    # lambdas: |a, b| -> expr   (body runs to the closing bracket/comma at depth 0)
    out = ''; i = 0
    for m in re.finditer(r'\|([\w, ]*)\|\s*->\s*', s):
        if m.start() < i: continue
        j = m.end(); d = 0
        while j < len(s):
            c = s[j]
            if c in '([{': d += 1
            elif c in ')]}':
                if d == 0: break
                d -= 1
            elif c in ',\n' and d == 0: break
            j += 1
        out += s[i:m.start()] + f'function({m.group(1)}) return ' + s[m.end():j].rstrip() + ' end '
        i = j
    s = out + s[i:]
    return s

if __name__ == '__main__':
    root = pathlib.Path(sys.argv[1]); n = 0
    for p in root.rglob('*.lua'):
        src = p.read_text(encoding='utf-8', errors='surrogateescape')
        if not re.search(r'\bcontinue\b|\+=|-=|\*=|/=|\.\.=|\?\.|\|\s*->', src): continue
        new = convert(src)
        if new != src: p.write_text(new, encoding='utf-8', errors='surrogateescape'); n += 1
    print('converted', n, 'files')
