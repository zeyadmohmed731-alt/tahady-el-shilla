import json, random, re, sys
rng = random.Random(2026)
Q = []   # dicts
def add(cat, diff, body, correct, wrongs, expl=''):
    opts = [correct] + list(wrongs)
    assert len(opts) == 4 and len(set(map(str, opts))) == 4, (body, opts)
    order = list(range(4)); rng.shuffle(order)
    options = [str(opts[i]) for i in order]
    Q.append(dict(category=cat, difficulty=diff, body=body, options=options, correct_index=options.index(str(correct)), explanation=expl))
# ---- handwritten
for line in open('hand.txt', encoding='utf-8').read().split('\n'):
    if not line.strip(): continue
    p = line.split('|'); assert len(p) == 8, line
    add(p[0], p[1], p[2], p[3], p[4:7], p[7])
# ---- capitals (geography)
CAP = """مصر|القاهرة;السعودية|الرياض;الإمارات|أبوظبي;قطر|الدوحة;الكويت|مدينة الكويت;البحرين|المنامة;عُمان|مسقط;اليمن|صنعاء;العراق|بغداد;سوريا|دمشق;لبنان|بيروت;الأردن|عمّان;ليبيا|طرابلس;تونس|تونس;الجزائر|الجزائر;المغرب|الرباط;السودان|الخرطوم;الصومال|مقديشو;موريتانيا|نواكشوط;
تركيا|أنقرة;إيران|طهران;باكستان|إسلام آباد;الهند|نيودلهي;بنغلاديش|دكا;أفغانستان|كابول;الصين|بكين;اليابان|طوكيو;كوريا الجنوبية|سول;تايلاند|بانكوك;فيتنام|هانوي;ماليزيا|كوالالمبور;الفلبين|مانيلا;
روسيا|موسكو;أوكرانيا|كييف;بولندا|وارسو;ألمانيا|برلين;فرنسا|باريس;إيطاليا|روما;إسبانيا|مدريد;البرتغال|لشبونة;بريطانيا|لندن;أيرلندا|دبلن;هولندا|أمستردام;بلجيكا|بروكسل;سويسرا|برن;النمسا|فيينا;اليونان|أثينا;السويد|ستوكهولم;النرويج|أوسلو;الدنمارك|كوبنهاغن;فنلندا|هلسنكي;التشيك|براغ;المجر|بودابست;رومانيا|بوخارست;بلغاريا|صوفيا;صربيا|بلغراد;كرواتيا|زغرب;
الولايات المتحدة|واشنطن العاصمة;كندا|أوتاوا;المكسيك|مكسيكو سيتي;البرازيل|برازيليا;الأرجنتين|بوينس آيرس;تشيلي|سانتياغو;بيرو|ليما;كولومبيا|بوغوتا;فنزويلا|كاراكاس;كوبا|هافانا;
أستراليا|كانبيرا;نيوزيلندا|ويلينغتون;نيجيريا|أبوجا;كينيا|نيروبي;إثيوبيا|أديس أبابا;غانا|أكرا;السنغال|داكار;أوغندا|كمبالا;أنغولا|لواندا;زيمبابوي|هراري;الكاميرون|ياوندي;مالي|باماكو;النيجر|نيامي"""
pairs = [tuple(x.strip().split('|')) for x in re.split(r'[;\n]', CAP) if x.strip()]
assert all(len(p) == 2 for p in pairs)
caps = [c for _, c in pairs]
for i, (country, cap) in enumerate(pairs):
    diff = 'easy' if i < 20 else ('medium' if i < 55 else 'hard')
    pool = [c for c in caps if c != cap]; w = rng.sample(pool, 3)
    add('geography', diff, f'ما عاصمة {country}؟', cap, w, f'عاصمة {country} هي {cap}.')
# ---- chemical symbols (science)
EL = [('H','الهيدروجين'),('He','الهيليوم'),('Li','الليثيوم'),('C','الكربون'),('N','النيتروجين'),('O','الأكسجين'),('Na','الصوديوم'),('Mg','المغنيسيوم'),('Al','الألومنيوم'),('Si','السيليكون'),('P','الفوسفور'),('S','الكبريت'),('Cl','الكلور'),('K','البوتاسيوم'),('Ca','الكالسيوم'),('Fe','الحديد'),('Cu','النحاس'),('Zn','الزنك'),('Ag','الفضة'),('Au','الذهب'),('Hg','الزئبق'),('Pb','الرصاص'),('Sn','القصدير'),('U','اليورانيوم'),('Ne','النيون'),('Ar','الأرجون'),('I','اليود'),('Ni','النيكل'),('Pt','البلاتين'),('Ti','التيتانيوم')]
syms = [s for s, _ in EL]
for i, (sym, name) in enumerate(EL):
    diff = 'easy' if i < 8 else ('medium' if i < 20 else 'hard')
    w = rng.sample([s for s in syms if s != sym], 3)
    add('science', diff, f'ما الرمز الكيميائي لعنصر {name}؟', sym, w, f'رمز {name} هو {sym}.')
# ---- math (computed, so correct by construction)
def wrongs_num(v, rng, spread):
    s = set()
    while len(s) < 3:
        d = rng.choice([-1, 1]) * rng.randint(1, spread)
        if v + d >= 0 and v + d != v: s.add(v + d)
    return sorted(s)
seen = set()
def addm(diff, body, ans, spread, expl):
    if body in seen: return
    seen.add(body); add('math', diff, body, ans, wrongs_num(ans, rng, spread), expl)
n = 0
while n < 50:
    a, b = rng.randint(11, 89), rng.randint(11, 89); t = rng.choice(['+', '-', 'x'])
    if t == '+': addm('easy', f'ما ناتج جمع {a} و {b}؟', a + b, 9, f'{a} + {b} = {a+b}')
    elif t == '-':
        a, b = max(a, b), min(a, b); addm('easy', f'ما ناتج طرح {b} من {a}؟', a - b, 9, f'{a} - {b} = {a-b}')
    else:
        a, b = rng.randint(3, 12), rng.randint(3, 12); addm('easy', f'ما ناتج ضرب {a} في {b}؟', a * b, 8, f'{a} × {b} = {a*b}')
    n = len([1 for q in Q if q['category'] == 'math' and q['difficulty'] == 'easy'])
n = 0
while n < 60:
    t = rng.choice(['add3', 'mul', 'pct', 'div'])
    if t == 'add3': a, b = rng.randint(120, 899), rng.randint(120, 899); addm('medium', f'ما ناتج جمع {a} و {b}؟', a + b, 20, f'{a} + {b} = {a+b}')
    elif t == 'mul': a, b = rng.randint(12, 49), rng.randint(3, 9); addm('medium', f'ما ناتج ضرب {a} في {b}؟', a * b, 12, f'{a} × {b} = {a*b}')
    elif t == 'pct': p = rng.choice([10, 20, 25, 50]); base = rng.choice([40, 60, 80, 120, 200, 240, 400]); addm('medium', f'كم يساوي {p}% من {base}؟', base * p // 100, 10, f'{p}% من {base} = {base*p//100}')
    else: b = rng.randint(3, 12); q = rng.randint(6, 25); addm('medium', f'ما ناتج قسمة {b*q} على {b}؟', q, 6, f'{b*q} ÷ {b} = {q}')
    n = len([1 for q in Q if q['category'] == 'math' and q['difficulty'] == 'medium'])
n = 0
while n < 60:
    t = rng.choice(['sq', 'sqrt', 'pow', 'sum', 'mul'])
    if t == 'sq': a = rng.randint(12, 30); addm('hard', f'ما مربع العدد {a}؟', a * a, 30, f'{a} × {a} = {a*a}')
    elif t == 'sqrt': a = rng.randint(11, 40); addm('hard', f'ما الجذر التربيعي للعدد {a*a}؟', a, 4, f'{a} × {a} = {a*a}')
    elif t == 'pow': e = rng.randint(6, 12); addm('hard', f'كم يساوي 2 مرفوعًا للقوة {e}؟', 2 ** e, 64, f'2^{e} = {2**e}')
    elif t == 'sum': k = rng.randint(10, 30); addm('hard', f'ما مجموع الأعداد الصحيحة من 1 إلى {k}؟', k * (k + 1) // 2, 15, f'المجموع = {k}×{k+1}÷2 = {k*(k+1)//2}')
    else: a, b = rng.randint(13, 39), rng.randint(12, 29); addm('hard', f'ما ناتج ضرب {a} في {b}؟', a * b, 25, f'{a} × {b} = {a*b}')
    n = len([1 for q in Q if q['category'] == 'math' and q['difficulty'] == 'hard'])
# ---- number sequences (puzzles, computed)
seqs = set(); k = 0
while k < 40:
    t = rng.choice(['arith', 'geo', 'sq', 'fib'])
    if t == 'arith': a, d = rng.randint(1, 20), rng.randint(2, 9); s = [a + d * i for i in range(5)]; nxt = a + d * 5; diff = 'easy'; ex = f'تزداد كل مرة بمقدار {d}.'
    elif t == 'geo': a, r = rng.randint(1, 5), rng.choice([2, 3]); s = [a * r ** i for i in range(5)]; nxt = a * r ** 5; diff = 'medium'; ex = f'كل عدد هو العدد السابق مضروبًا في {r}.'
    elif t == 'sq': a = rng.randint(1, 6); s = [(a + i) ** 2 for i in range(5)]; nxt = (a + 5) ** 2; diff = 'medium'; ex = 'هذه مربعات أعداد متتالية.'
    else: x, y = rng.randint(1, 4), rng.randint(2, 6); s = [x, y]; [s.append(s[-1] + s[-2]) for _ in range(3)]; nxt = s[-1] + s[-2]; diff = 'hard'; ex = 'كل عدد هو مجموع العددين السابقين له.'
    body = 'ما العدد التالي في المتتالية: ' + '، '.join(map(str, s)) + '، ...؟'
    if body in seqs: continue
    seqs.add(body); add('puzzles', diff, body, nxt, wrongs_num(nxt, rng, 8), ex); k += 1
# ---- dedupe against hand + sanity
bodies = set(); final = []
for q in Q:
    if q['body'] in bodies: continue
    bodies.add(q['body']); final.append(q)
for q in final:
    assert len(q['options']) == 4 and len(set(q['options'])) == 4 and 0 <= q['correct_index'] < 4 and 3 <= len(q['body']) <= 300
json.dump(final, open('questions.json', 'w'), ensure_ascii=False, indent=0)
from collections import Counter
print(len(final)); c = Counter((q['category'], q['difficulty']) for q in final)
cats = sorted({k[0] for k in c}); print({cat: sum(v for k, v in c.items() if k[0] == cat) for cat in cats})
