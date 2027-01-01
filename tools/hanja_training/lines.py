"""공개 글꼴로 족보 인쇄를 흉내 낸 한자 열 그림과 정답을 만든다.

실제 족보 사진은 쓰지 않는다. 상투어 목록에는 시험 쪽에도 나오는 흔한 말이 들어 있다. 흐림, 번짐, 낮은 해상도, 괘선, 옆 열,
작은 한글 음, 앱이 이름을 다시 늘어놓은 보기를 섞는다.
"""
import glob
import io
import os
import pathlib
import unicodedata

import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from fontTools.ttLib import TTFont

HERE = pathlib.Path(__file__).resolve().parent
FONT_DIR = os.environ.get("HANJA_FONTS", str(HERE / "fonts"))
C = (HERE.parent.parent / "assets/ocr/ppocrv6_characters.txt").read_text(encoding="utf-8").split("\n")
IDX = {c: i + 1 for i, c in reversed(list(enumerate(C)))}
KS = sorted(
    {
        unicodedata.normalize("NFKC", bytes([a, b]).decode("euc-kr"))
        for a in range(0xCA, 0xFE)
        for b in range(0xA1, 0xFF)
    }
)
KS = [c for c in KS if c in IDX]


def _b5(c):
    try:
        b = c.encode("big5")
        return len(b) == 2 and b[0] * 256 + b[1] <= 0xC67E
    except UnicodeEncodeError:
        return False


COMMON = [c for c in KS if _b5(c)]
RARE = [c for c in KS if not _b5(c)]  # 빅5 1수준은 자주 쓰는 글자
FONTS = {
    f: set(TTFont(f, lazy=True).getBestCmap()) for f in sorted(glob.glob(f"{FONT_DIR}/*.?t?"))
}
VAL = [f"{FONT_DIR}/{name}" for name in ("BIZUDMincho-Regular.ttf", "YujiSyuku-Regular.ttf")]  # 학습에 쓰지 않고 확인에만 쓴다
HANJA = [f for f in FONTS if sum(ord(k) in FONTS[f] for k in KS) > 3500]
TRAIN = [f for f in HANJA if f not in VAL]
KOR = [f for f in FONTS if 0xAC00 in FONTS[f]]
G = "甲乙丙丁戊己庚辛壬癸"
J = "子丑寅卯辰巳午未申酉戌亥"
N = "一二三四五六七八九"
D = "子丑寅卯辰巳午未申酉戌亥壬癸甲乙丙丁庚辛艮坤巽乾"
S = "金李朴崔鄭姜趙尹張林韓吳申徐權黃安宋柳洪全高文孫梁裵白許南沈盧河郭成車朱禹具辛任羅田閔兪陳池嚴元蔡千方康孔玄咸卞廉邊呂秋都魯石愼蘇薛宣周吉魏延表明奇房潘琴玉陸孟杜丁"
PL = "慶州全州金海密陽安東坡平光山羅州南原淸州晉州順興豐壤咸平海州延安原州江陵水原南陽陽川昌寧草溪河東潭陽務安東萊星州仁同善山尙州固城居昌陜川咸陽宜寧"
PL = [PL[i : i + 2] for i in range(0, len(PL) - 1, 2)]
W = "通政大夫 嘉善大夫 折衝將軍 副護軍 僉知中樞府事 同知中樞府事 司憲府監察 縣監 郡守 縣令 府使 牧使 觀察使 訓鍊院判官 主簿 參奉 進士 生員 承旨 判書 參判 參議 正郞 佐郞 直長 奉事 學生 通德郞 宣敎郞 將仕郞 司果 司正 宣傳官 兵曹 吏曹 戶曹 禮曹 刑曹 工曹 贈 諡 文科 武科 司馬 及第 壯元 享年 壽 墓 合窆 雙墳 祔葬 先塋 失傳 有碣 碑文 撰 行狀 文集 孝行 旌閭 受業 遺稿 天性 寬厚 孝友 篤志 學行 出系 生父 養子 系子 無后 无后 出后 見上 見下 未單 配 繼配 夫人 淑夫人 貞夫人 孺人 恭人 宜人 令人 忌日 太祖 定宗 太宗 世宗 文宗 端宗 世祖 睿宗 成宗 燕山 中宗 仁宗 明宗 宣祖 光海 仁祖 孝宗 顯宗 肅宗 景宗 英祖 正祖 純祖 憲宗 哲宗 高宗 隆熙 洪武 永樂 萬曆 康熙 乾隆 嘉慶 道光 光緖".split()


def ch(r, s):
    return s[r.integers(len(s))]


def nm(r, k=None):
    return "".join(
        ch(r, COMMON if r.random() < 0.8 else RARE) for _ in range(k or r.integers(1, 3))
    )


def gj(r):
    i = r.integers(60)
    return G[i % 10] + J[i % 12]


def day(r):
    m = ch(
        r,
        [
            "正",
            "二",
            "三",
            "四",
            "五",
            "六",
            "七",
            "八",
            "九",
            "十",
            "十一",
            "十二",
            "閏三",
            "閏六",
        ],
    )
    d = int(r.integers(1, 31))
    t = ["", "十", "二十", "三十"][d // 10] + ("" if d % 10 == 0 else N[d % 10 - 1])
    return m + "月" + t + "日"


def piece(r):
    k = r.integers(15)
    if k == 0:
        return ch(r, ["子", "女", "二子", "三子", "系子", "四子", "婿"]) + (
            nm(r) if r.random() < 0.7 else ch(r, S) + nm(r)
        )
    if k == 1:
        return "字" + nm(r, 2)
    if k == 2:
        return "號" + nm(r, 1) + ch(r, "庵齋堂軒亭溪谷峯隱湖村山")
    if k == 3:
        return gj(r) + ch(r, ["生", "卒", "年", "歿"])
    if k == 4:
        return day(r) + ch(r, ["生", "卒", "忌", ""])
    if k == 5:
        return "配" + ch(r, PL) + ch(r, S) + "氏"
    if k == 6:
        return "父" + nm(r, 2) + "祖" + nm(r, 2) + ("曾祖" + nm(r, 2) if r.random() < 0.5 else "")
    if k == 7:
        return "外祖" + ch(r, PL) + ch(r, S) + nm(r, 2)
    if k == 8:
        return (
            "墓"
            + nm(r, 2)
            + ch(r, "洞里面山谷峙峴村")
            + ch(r, D)
            + "坐"
            + ch(r, ["", "合窆", "雙墳", "有碣"])
        )
    if k == 9:
        return ch(r, W) + ch(r, W)
    if k == 10:
        return ch(r, PL) + "人"
    if k == 11:
        return ch(r, W) + gj(r) + day(r)
    return nm(r, int(r.integers(1, 4)))


def text(r):
    L = int(r.integers(1, 9)) if r.random() < 0.9 else int(r.integers(9, 14))
    t = ""
    while len(t) < L:
        t += piece(r)
    a = int(r.integers(0, max(1, len(t) - L + 1)))
    return t[a : a + L]


HGN = "격핵현오성갑승렬훈동병길욱직두집철택석진담재흠상형도원필화주달춘태숙낙삼생졸배묘자부조인술축묘년월일신경임계갑을병정무기나라다마바사아자하고노도로모보소조호구누두루무부수우주후그느드르므스으즈흐기니디리미비시이지히"
HG = "가나다라마바사아자차카타파하"


def hangul(r):
    return "".join(
        (
            chr(int(r.integers(0xAC00, 0xD7A4)))
            if r.random() < 0.3
            else ch(
                r,
                "생졸년월일묘배자호부조증손처남녀씨공파대이김박최정강조윤장임의는에을를하였다가고",
            )
        )
        for _ in range(r.integers(1, 5))
    )


_c = {}


def font(f, s):
    if (f, s) not in _c:
        _c[(f, s)] = ImageFont.truetype(f, s)
    return _c[(f, s)]


def degrade(im, r, px):
    "px=원본에서 한 글자의 크기. im은 크게 그린 회색 그림"
    a = np.asarray(im).astype("f4")
    if r.random() < 0.35:
        im = im.filter((ImageFilter.MinFilter if r.random() < 0.75 else ImageFilter.MaxFilter)(3))
    a = np.asarray(im).astype("f4")
    if r.random() < 0.4:  # 먹이 고르지 않은 인쇄
        n = (
            np.asarray(
                Image.fromarray(
                    (r.random((max(2, im.height // 6), max(2, im.width // 6))) * 255).astype("u1")
                ).resize(im.size, 2)
            ).astype("f4")
            / 255
        )
        a = 255 - (255 - a) * np.clip(1.25 - n * r.uniform(0.2, 0.9), 0, 1)
    ink = r.uniform(0, 75)
    paper = r.uniform(205, 255)
    a = ink + (paper - ink) * a / 255
    im = Image.fromarray(np.clip(a, 0, 255).astype("u1"))
    return im


def line(r, fonts, txt=None, vertical=True):
    for _ in range(20):
        f = fonts[r.integers(len(fonts))]
        t = txt or text(r)
        t = "".join(c for c in t if ord(c) in FONTS[f] and (c in IDX))
        if t:
            break
    B = 64
    gap = r.uniform(-0.06, 0.6) if r.random() < 0.75 else r.uniform(0.5, 1.4)
    W = int(B * r.uniform(1.05, 1.5))
    step = int(B * (1 + gap))
    H = step * len(t) + int(B * r.uniform(0.1, 1))
    tail = ""
    if r.random() < 0.22:  # 이름 아래 작은 한글 음
        tail = "".join(ch(r, HGN) for _ in range(r.integers(1, 4)))
        H += int(B * (0.5 + 0.55 * len(tail)))
    im = Image.new("L", (W, H), 255)
    d = ImageDraw.Draw(im)
    fo = font(f, B)
    y = int(B * r.uniform(0.02, 0.35))
    x0 = (W - B) / 2 + r.uniform(-0.08, 0.08) * B
    big = r.random() < 0.15
    for i, c in enumerate(t):
        s = B
        d.text((x0 + B / 2 + r.uniform(-1.5, 1.5), y + B / 2), c, 0, font=fo, anchor="mm")
        y += step
    if tail:
        kf = KOR[r.integers(len(KOR))]
        ks = int(B * r.uniform(0.4, 0.6))
        kx = W * r.uniform(0.3, 0.8)
        y += B * r.uniform(-0.1, 0.4)
        for c in tail:
            d.text((kx, y + ks / 2), c, 0, font=font(kf, ks), anchor="mm")
            y += ks * 1.1
    if r.random() < 0.35:  # 위아래 구획선. 글자가 아니므로 정답에 넣지 않는다
        for yy in ([1], [H - 2], [1, H - 2])[r.integers(3)]:
            yy = yy + (r.uniform(0, B * 0.12) if yy < H / 2 else -r.uniform(0, B * 0.12))
            a, b = (0, W) if r.random() < 0.8 else sorted(r.uniform(0, W, 2))
            k = int(r.integers(1, 6))
            d.line((a, yy, b, yy + r.uniform(-2, 2)), fill=int(r.integers(0, 110)), width=k)
            if r.random() < 0.25:
                d.line(
                    (a, yy + (8 if yy < H / 2 else -8), b, yy + (8 if yy < H / 2 else -8)),
                    fill=60,
                    width=max(1, k // 2),
                )
    if r.random() < 0.18:  # 옆 열이나 괘선이 조금 들어온 모습
        if r.random() < 0.5:
            x = 0 if r.random() < 0.5 else W - 1
            d.line((x, 0, x, H), fill=int(r.integers(0, 120)), width=int(r.integers(1, 4)))
        else:
            q = "".join(ch(r, KS) for _ in t)
            yy = r.uniform(0, B)
            xx = -B * 0.42 if r.random() < 0.5 else W + B * 0.42
            for c in q:
                d.text((xx, yy), c, 0, font=fo, anchor="mm")
                yy += step
    if r.random() < 0.3:
        im = im.rotate(r.uniform(-1.6, 1.6), expand=False, fillcolor=255, resample=2)
    px = float(np.exp(r.uniform(np.log(10.5), np.log(46))))
    im = degrade(im, r, px)
    k = px / B
    sm = im.resize(
        (max(6, round(W * k)), max(8, round(H * k))),
        [Image.BOX, Image.BILINEAR, Image.LANCZOS, Image.BICUBIC][r.integers(4)],
    )
    if r.random() < 0.3:
        sm = sm.filter(ImageFilter.GaussianBlur(r.uniform(0.2, 0.035 * px + 0.2)))
    a = np.asarray(sm).astype("f4")
    a = a[..., None] * r.uniform(0.94, 1.02, (1, 1, 3))
    a += r.normal(0, r.uniform(0, 7), a.shape[:2] + (1,)) + r.normal(0, r.uniform(0, 3), a.shape)
    sm = Image.fromarray(np.clip(a, 0, 255).astype("u1"))
    if r.random() < 0.65:
        b = io.BytesIO()
        sm.save(b, "JPEG", quality=int(r.integers(35, 95)))
        sm = Image.open(b).convert("RGB")
    if px < 26 or r.random() < 0.3:  # 앱은 작은 사진을 키워서 읽는다
        z = max(1, r.uniform(28, 75) / px)
        sm = sm.resize(
            (max(8, round(sm.width * z)), round(sm.height * z)),
            Image.BICUBIC if r.random() < 0.6 else Image.BILINEAR,
        )
    return sm, t


def tensor(im, vertical=True, h=48):
    if vertical:
        im = im.rotate(90, expand=True)
    w = min(960, max(16, round(im.width * h / im.height)))
    im = im.resize((w, h), Image.BOX if im.height > h else Image.BILINEAR)
    return np.asarray(im)[..., ::-1].transpose(2, 0, 1).copy()


def across(r, fonts):
    "바로 선 글자를 가로로 늘어놓은 줄(섞인 열을 읽을 때의 모양). 한글도 섞는다"
    f = fonts[r.integers(len(fonts))]
    t = ""
    while len(t) < r.integers(3, 12):
        t += hangul(r) if r.random() < 0.6 else piece(r)[:4]
    t = "".join(c for c in t if ord(c) in FONTS[f]) or "子"
    B = 48
    st = int(B * r.uniform(1, 1.4))
    im = Image.new("L", (st * len(t) + 20, int(B * r.uniform(1.05, 1.4))), 255)
    d = ImageDraw.Draw(im)
    for i, c in enumerate(t):
        d.text((10 + st * (i + 0.5), im.height / 2), c, 0, font=font(f, B), anchor="mm")
    lab = "".join(c for c in t if c in IDX and "\u4e00" <= c <= "\u9fff")
    im = degrade(im, r, 30)
    k = r.uniform(0.3, 1)
    im = im.resize((max(8, int(im.width * k)), max(8, int(im.height * k))), Image.BOX).convert(
        "RGB"
    )
    return im, lab


def sounds(r):
    "한글 음만 적힌 열. 정답은 빈칸이다"
    f = KOR[r.integers(len(KOR))]
    n = int(r.integers(2, 8))
    B = 40
    st = int(B * r.uniform(1, 2))
    W = int(B * r.uniform(1.1, 1.8))
    im = Image.new("L", (W, st * n + 20), 255)
    d = ImageDraw.Draw(im)
    for i in range(n):
        d.text((W / 2, 10 + st * (i + 0.5)), ch(r, HGN), 0, font=font(f, B), anchor="mm")
    im = degrade(im, r, 30)
    k = r.uniform(0.25, 0.8)
    im = im.resize((max(8, int(im.width * k)), max(8, int(im.height * k))), Image.BOX).convert(
        "RGB"
    )
    z = r.uniform(1, 2.5)
    return im.resize((int(im.width * z), int(im.height * z)), Image.BICUBIC)


def strip(r, fonts):
    "앱이 이름 열을 글자별로 잘라 가로로 다시 늘어놓은 보기: 글자마다 64칸에 맞추고 80칸 간격"
    f = fonts[r.integers(len(fonts))]
    m = ch(r, ["子", "子", "子", "女", "女", "婿", "系子", "男", ""])
    t = m
    if m in ("子", "女", "男") and r.random() < 0.35:
        t += ch(r, "一二三四五六七")
    t += (ch(r, S) if m in ("女", "婿") else "") + nm(r, int(r.integers(1, 4)))
    t = "".join(c for c in t if ord(c) in FONTS[f] and c in IDX)[:6] or "子"
    px = float(np.exp(r.uniform(np.log(11), np.log(60))))
    fo = font(f, 96)
    paper = int(r.integers(235, 256))
    gs = []
    lab = t
    cells = list(t)
    if r.random() < 0.12:
        cells.append(None)
    im = Image.new("RGB", (len(cells) * 80 + 24, 88), (255,) * 3)
    for i, c in enumerate(cells):
        g = Image.new("L", (260, 260), 255)
        d = ImageDraw.Draw(g)
        if c is None:
            kf = font(KOR[r.integers(len(KOR))], 48)
            for j in range(r.integers(1, 3)):
                d.text((130, 80 + 50 * j), ch(r, HGN), 0, font=kf, anchor="mm")
        else:
            d.text((130, 130), c, 0, font=fo, anchor="mm")
        bb = g.point(lambda v: 255 - v).getbbox()
        if not bb:
            return strip(r, fonts)
        e = int(r.integers(0, 5))
        g = g.crop((max(0, bb[0] - e), max(0, bb[1] - e), bb[2] + e, bb[3] + e))
        g = degrade(g, r, px)
        k = px / 96
        g = g.resize(
            (max(3, round(g.width * k)), max(3, round(g.height * k))),
            Image.BOX if r.random() < 0.5 else Image.BILINEAR,
        )
        a = np.asarray(g).astype("f4")
        a += r.normal(0, r.uniform(0, 6), a.shape)
        g = Image.fromarray(np.clip(a, 0, 255).astype("u1"))
        z = min(64 / g.width, 64 / g.height)
        g = g.resize(
            (max(1, round(g.width * z)), max(1, round(g.height * z))),
            Image.BILINEAR if r.random() < 0.6 else Image.BICUBIC,
        ).convert("RGB")
        im.paste(g, (12 + i * 80 + (64 - g.width) // 2, 12 + (64 - g.height) // 2))
    return im, lab
