"""The server's soundboard, made here: computed waves, and Medium's own opening (CC0, see CREDITS.md).   python3 -I make.py <folder for the mp3s>"""
import array, math, pathlib, random, subprocess, sys, wave
SR, OUT = 48000, pathlib.Path(sys.argv[1]); OUT.mkdir(parents=True, exist_ok=True); OPEN = pathlib.Path(__file__).resolve().parents[3] / 'launcher/Resources/Sounds/opening.m4a'; random.seed(7)
def new(s): return [0.0] * int(s * SR)
def put(o, at, s, f):
    a = int(at * SR)
    for i in range(min(int(s * SR), len(o) - a)): o[a + i] += f(i / SR)
def saw(p, n=14): return sum(math.sin(2 * math.pi * p * k) / k for k in range(1, n))
def clip(x): return math.tanh(x)
def room(o, s=.9, k=.35):
    """A little echo from many delays."""
    for d, g in ((.0297, .72), (.0371, .70), (.0411, .68), (.0437, .66)):
        n = int(d * SR); line = [0.0] * n; g **= (.9 / s) * .5
        for i in range(len(o)): y = line[i % n]; line[i % n] = o[i] * .25 + y * g; o[i] += y * k
    return o
def save(name, o):
    top = max(map(abs, o)) or 1; w = wave.open(str(OUT / f'{name}.wav'), 'wb'); w.setparams((1, 2, SR, 0, 'NONE', '')); w.writeframes(array.array('h', (int(x / top * 30000) for x in o)).tobytes()); w.close(); mp3(name, OUT / f'{name}.wav', 'anull'); (OUT / f'{name}.wav').unlink()
def mp3(name, src, f): subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', str(src), '-af', f, '-t', '5', '-ar', '48000', '-b:a', '160k', str(OUT / f'{name}.mp3')], check=True)

def horn():
    o = new(2.3)
    for at, s in ((0, .14), (.2, .14), (.4, .14), (.6, 1.3)):
        for f in (466, 587, 703): put(o, at, s, lambda t, f=f, s=s: clip(2.2 * saw(f * (1 + .10 * math.exp(-t * 45)) * t + .004 * math.sin(38 * t))) * min(1, t * 200) * min(1, (s - t) * 25))
    save('airhorn', room(o, .6, .25))
def trombone():
    o = new(4.2)
    for at, s, f, last in ((0, .5, 293.7, 0), (.55, .5, 277.2, 0), (1.1, .5, 261.6, 0), (1.65, 2.2, 246.9, 1)):
        ph = [0.0, 0.0]
        def v(t, f=f, s=s, last=last):
            p = f * (1 - .05 * math.exp(-t * 18)) * (1 + (last * .035 * math.sin(2 * math.pi * 5.2 * t) - last * .05 * t / s)); ph[0] += p / SR
            wah = .5 + .5 * math.sin(2 * math.pi * (5.2 * t if last else 1.6 * t) - 1.2); n = 3 + 9 * wah
            return sum(math.sin(2 * math.pi * ph[0] * k) / k ** .8 * max(0, min(1, n - k)) for k in range(1, 13)) * min(1, t * 30) * min(1, (s - t) * 10)
        put(o, at, s, v)
    save('sad-trombone', room(o, .8, .2))
def rimshot():
    o = new(2.4)
    def drum(at, f, g=1):
        put(o, at, .35, lambda t: g * (math.sin(2 * math.pi * (f * t + 26 * (1 - math.exp(-t * 28)) / 9)) * math.exp(-t * 13) + .5 * random.uniform(-1, 1) * math.exp(-t * 60)))
    drum(0, 175); drum(.17, 130, 1.1)
    put(o, .52, .5, lambda t: 1.2 * math.sin(2 * math.pi * (58 * t + 3 * (1 - math.exp(-t * 30)))) * math.exp(-t * 9))
    last = [0.0]
    def crash(t): x = random.uniform(-1, 1); y = x - last[0]; last[0] = x; return y * .55 * math.exp(-t * 3.1) + .10 * sum(math.sin(2 * math.pi * f * t) for f in (3170, 4290, 5410, 6830, 8120)) * math.exp(-t * 5)
    put(o, .52, 1.8, crash); save('ba-dum-tss', room(o, .7, .15))
def boom():
    o = new(3.4)
    put(o, .02, 3.2, lambda t: clip(5 * math.sin(2 * math.pi * (38 * t + 7 * (1 - math.exp(-t * 11)))) * math.exp(-t * 1.9)) + .7 * random.uniform(-1, 1) * math.exp(-t * 45) + .35 * math.sin(2 * math.pi * 76 * t) * math.exp(-t * 2.5)); save('boom', room(o, 1.8, .5))
def error():
    o = new(3.6); n = 0; at = 0.0; gap = .42
    while at < 3.0:      # an error message, then far too many of them
        for f, g in ((622, 1), (466, .8), (311, .7)): put(o, at, .4, lambda t, f=f, g=g: g * (math.sin(2 * math.pi * f * t) + .4 * math.sin(4 * math.pi * f * t)) * math.exp(-t * 9) * min(1, t * 400))
        n += 1; at += gap; gap = max(.045, gap * .80)
    save('error-error-error', [clip(x * .9) for x in o])
def victory():
    o = new(3.6); sq = lambda p, d=.25: (1 if p % 1 < d else -1) * .5
    notes = [(0, .13, 523.3), (.15, .13, 523.3), (.30, .13, 523.3), (.45, .42, 523.3), (.90, .42, 415.3), (1.35, .42, 466.2), (1.80, .26, 523.3), (2.10, .13, 466.2), (2.25, 1.25, 523.3)]
    for at, s, f in notes:
        for m, g in ((1, 1), (.75, .6), (1.25 if f == 523.3 else 1.2, .5)): put(o, at, s, lambda t, f=f, m=m, g=g, s=s: g * sq(f * m * t * (1 + .004 * math.sin(38 * t))) * min(1, (s - t) * 40) * (1 - .3 * t / s))
        put(o, at, s, lambda t, f=f, s=s: 1.3 * (abs((f / 4 * t) % 1 - .5) * 4 - 1) * min(1, (s - t) * 40))
    save('gg', o)
mp3('medium', OPEN, 'loudnorm=I=-15')
mp3('medium-deep-fried', OPEN, 'aresample=48000,loudnorm=I=-12,aresample=48000,bass=g=26:f=95:w=0.7,treble=g=9:f=3200,volume=20dB,alimiter=limit=0.9:level=0,acrusher=bits=5:mix=0.75:mode=log:aa=0:samples=7,volume=14dB,asoftclip=type=hard:threshold=0.75,vibrato=f=6:d=0.25,bass=g=10:f=70,alimiter=limit=0.85:level=0')
for f in (horn, trombone, rimshot, boom, error, victory): f()
