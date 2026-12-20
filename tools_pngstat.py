import zlib, struct, sys

def load_rgb(path):
    d = open(path, 'rb').read()
    assert d[:8] == b'\x89PNG\r\n\x1a\n'
    pos = 8; idat = b''; w = h = bd = ct = None
    while pos < len(d):
        ln, typ = struct.unpack('>I4s', d[pos:pos+8]); data = d[pos+8:pos+8+ln]; pos += 12 + ln
        if typ == b'IHDR':
            w, h, bd, ct = struct.unpack('>IIBB', data[:10])
        elif typ == b'IDAT':
            idat += data
        elif typ == b'IEND':
            break
    assert bd == 8 and ct in (2, 6), (bd, ct)
    bpp = 3 if ct == 2 else 4
    raw = zlib.decompress(idat)
    stride = w * bpp
    out = bytearray(h * stride)
    prev = bytearray(stride)
    p = 0
    for y in range(h):
        f = raw[p]; p += 1
        line = bytearray(raw[p:p+stride]); p += stride
        if f == 1:
            for i in range(bpp, stride): line[i] = (line[i] + line[i-bpp]) & 255
        elif f == 2:
            for i in range(stride): line[i] = (line[i] + prev[i]) & 255
        elif f == 3:
            for i in range(stride):
                a = line[i-bpp] if i >= bpp else 0
                line[i] = (line[i] + ((a + prev[i]) >> 1)) & 255
        elif f == 4:
            for i in range(stride):
                a = line[i-bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i-bpp] if i >= bpp else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2*c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 255
        out[y*stride:(y+1)*stride] = line
        prev = line
    return w, h, bpp, bytes(out)

def stat(path, x0=0, y0=0, step=8):
    w, h, bpp, buf = load_rgb(path)
    tot = 0.0; n = 0; dark = 0; bright = 0
    for y in range(y0, h, step):
        row = y * w * bpp
        for x in range(x0, w, step):
            i = row + x * bpp
            r, g, b = buf[i], buf[i+1], buf[i+2]
            l = 0.2126*r + 0.7152*g + 0.0722*b
            tot += l; n += 1
            if l < 8: dark += 1
            if l > 240: bright += 1
    return tot / n, 100.0 * dark / n, 100.0 * bright / n

if __name__ == '__main__':
    for p, x0 in [(a, 0) for a in sys.argv[1:]]:
        avg, dark, bright = stat(p, x0)
        print(f"{p.split('/')[-1]:22s} avgLuma={avg:6.2f}  dark={dark:5.1f}%  blown={bright:4.2f}%")
