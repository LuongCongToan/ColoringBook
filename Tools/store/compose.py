import sys, json, os
from PIL import Image, ImageDraw, ImageFont, ImageFilter
SP = sys.argv[1]; OUT = sys.argv[2]; langs = sys.argv[3].split(','); devices = sys.argv[4].split(',')
C = json.load(open(f'{SP}/store/captions.json'))
FONTS = {'latin': f'{SP}/fonts-dl/Fredoka-Bold.ttf', 'ja': f'{SP}/fonts-dl/MPLUSRounded1c-ExtraBold.ttf', 'th': f'{SP}/fonts-dl/Mitr-SemiBold.ttf'}
INK = (40, 20, 92)
BG = ['FFE7A3', 'E9DAFF', 'D4F3E6', 'FFDCD3', 'DCEBFF', 'FFF0C7', 'F3E1FF']
SIZE = {'iphone': (1206, 2622), 'ipad': (2048, 2732)}
def hexrgb(h): return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))

def wrap(draw, text, font, maxw):
    lines = []
    for para in text.split('\n'):
        words = para.split(' ')
        cur = ''
        for w in words:
            t = (cur + ' ' + w).strip()
            if draw.textlength(t, font=font) <= maxw or not cur: cur = t
            else: lines.append(cur); cur = w
        lines.append(cur)
    return lines

def rounded(im, r):
    m = Image.new('L', im.size, 0); ImageDraw.Draw(m).rounded_rectangle([0, 0, im.size[0]-1, im.size[1]-1], r, fill=255)
    out = im.copy(); out.putalpha(m); return out

def compose(lang, dev, i, key):
    W, H = SIZE[dev]
    raw = Image.open(f'{SP}/store/raw/{dev}/{lang}/{key}.png').convert('RGB')
    base = hexrgb(BG[i % len(BG)])
    canvas = Image.new('RGB', (W, H), base)
    d = ImageDraw.Draw(canvas)
    # soft gradient to cream at the bottom
    for y in range(H):
        t = y / H
        c = tuple(int(base[k] * (1 - t * 0.55) + (255, 248, 235)[k] * t * 0.55) for k in range(3))
        d.line([(0, y), (W, y)], fill=c)
    # a few soft circles
    deco = Image.new('RGBA', (W, H), (0, 0, 0, 0)); dd = ImageDraw.Draw(deco)
    for (cx, cy, r, a) in [(0.08, 0.06, 0.18, 70), (0.95, 0.16, 0.12, 60), (0.9, 0.9, 0.25, 40)]:
        dd.ellipse([W*cx - W*r, H*cy - W*r, W*cx + W*r, H*cy + W*r], fill=(255, 255, 255, a))
    canvas.paste(deco, (0, 0), deco)
    # caption
    script = 'ja' if lang == 'ja' else 'th' if lang == 'th' else 'latin'
    fs = int(W * (0.072 if dev == 'iphone' else 0.056))
    top_area = int(H * (0.205 if dev == 'iphone' else 0.17))
    text = C[lang][i]
    while True:
        font = ImageFont.truetype(FONTS[script], fs)
        lines = wrap(d, text, font, W * 0.86)
        lh = int(fs * (1.18 if script != 'th' else 1.3))
        if len(lines) * lh <= top_area - H * 0.05 or fs < 40: break
        fs -= 4
    y = int((top_area - len(lines) * lh) / 2 + H * 0.02)
    for line in lines:
        tw = d.textlength(line, font=font)
        d.text(((W - tw) / 2, y), line, font=font, fill=INK)
        y += lh
    # screenshot
    scale = 0.78 if dev == 'iphone' else 0.80
    sw = int(W * scale); sh = int(raw.height * sw / raw.width)
    shot = raw.resize((sw, sh), Image.LANCZOS)
    r = int(sw * (0.075 if dev == 'iphone' else 0.03))
    shot = rounded(shot, r)
    x0 = (W - sw) // 2; y0 = top_area + int(H * 0.01)
    if y0 + sh > H - int(H * 0.025): y0 = H - int(H * 0.025) - sh
    shadow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([x0, y0 + 18, x0 + sw, y0 + sh + 18], r, fill=(40, 20, 92, 70))
    shadow = shadow.filter(ImageFilter.GaussianBlur(28))
    canvas.paste(shadow, (0, 0), shadow)
    # device-like border
    border = Image.new('RGBA', (sw + 24, sh + 24), (0, 0, 0, 0))
    ImageDraw.Draw(border).rounded_rectangle([0, 0, sw + 23, sh + 23], r + 12, fill=(255, 255, 255, 255))
    canvas.paste(border, (x0 - 12, y0 - 12), border)
    canvas.paste(shot, (x0, y0), shot)
    # first slide: the photo it came from, as a polaroid
    if key == '1-result' and os.path.exists(f'{SP}/showcase/p7.png'):
        ph = Image.open(f'{SP}/showcase/p7.png').convert('RGB')
        pw = int(W * (0.32 if dev == 'iphone' else 0.24)); phh = int(ph.height * pw / ph.width)
        ph = ph.resize((pw, phh), Image.LANCZOS)
        m = int(pw * 0.06)
        pol = Image.new('RGBA', (pw + 2*m, phh + 2*m + int(pw*0.14)), (255, 255, 255, 255))
        pol.paste(ph, (m, m))
        pol = pol.rotate(-8, expand=True, resample=Image.BICUBIC)
        sh2 = Image.new('RGBA', pol.size, (0, 0, 0, 0)); ImageDraw.Draw(sh2).bitmap((0, 0), pol.split()[3], fill=(40, 20, 92, 90))
        px = W - pol.size[0] - int(W*0.03); py = y0 + int(sh * (0.36 if dev == 'iphone' else 0.30))
        sh2 = sh2.filter(ImageFilter.GaussianBlur(18))
        canvas.paste(sh2, (px + 10, py + 16), sh2); canvas.paste(pol, (px, py), pol)
    out = f'{OUT}/{lang}/{dev}'; os.makedirs(out, exist_ok=True)
    canvas.save(f'{out}/{i+1:02d}.png', optimize=True)

for lang in langs:
    for dev in devices:
        for i, key in enumerate(C['order']):
            compose(lang, dev, i, key)
print('done')
