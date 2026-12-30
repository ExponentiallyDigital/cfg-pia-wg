#!/usr/bin/env python3
"""Builds the Play Store screenshots: a caption in large type over each app screenshot.

Usage:  python scripts/play-screenshots.py [NUMBER...]     every picture, or only those with these places in a set, from 1

Writes three sets of eight, all 9:16, with the same captions in the same order:

  play-store/screenshots/phone/phone-01.png ...  1080 x 1920, from the README screenshots in images/
  play-store/screenshots/tablet-7/T7-01.png ...  1080 x 1920, from play-store/screenshots/tablet-source/
  play-store/screenshots/tablet-10/T10-01.png ... 1440 x 2560, from the same tablet screenshots

Play's limits: phone and 7-inch, each side 320 to 3,840 px; 10-inch, each side 1,080 to 7,680 px;
PNG or JPEG up to 8 MB; 16:9 or 9:16. tablet-source/ holds tablet screenshots with every name,
address, MAC and credential already replaced by invented ones. Captions stay clear of Play's rules
for listing graphics: no rankings, no prices or offers, no calls to action.

Arabic captions are drawn by Chrome (arabic_text.py). Needs Pillow and a bold sans font: Noto Sans Bold, from Windows or a Noto install. Set
PLAY_SHOT_FONT to use another.
"""
import json
import os
import re
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import arabic_text  # noqa: E402
import patient_save  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'play-store', 'screenshots')

FONT_CANDIDATES = [
    os.environ.get('PLAY_SHOT_FONT', ''),
    'C:/Windows/Fonts/NotoSans-Bold.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf',
    '/usr/share/fonts/noto/NotoSans-Bold.ttf',
]

# The app's own colours (lib/app_colors.dart): background, surface, teal.
BG_TOP = (11, 13, 18)
BG_BOTTOM = (18, 20, 26)
TEAL = (0, 212, 170)
WHITE = (240, 242, 245)
BORDER = (42, 47, 58)

# Folder, file prefix (so each file says which Play slot it's for), size, and source.
SETS = [
    ('phone', 'phone', 1080, 1920, 'images'),
    ('tablet-7', 'T7', 1080, 1920, 'tablet-source'),
    ('tablet-10', 'T10', 1440, 2560, 'tablet-source'),
]

# In order: the first two or three show in search results, so they carry the app. Each entry is
# (phone screenshot in images/, tablet screenshot number in tablet-source/, caption).
SHOTS = [
    ('04.0-device-assignment.png', '01.png', 'Every device, its own VPN'),
    ('04.02-assign-device.png', '02.png', 'Tap a device. Pick a VPN. Done.'),
    ('04.031-assign-stopped-tunnel.png', '03.png', 'A kill switch for stock ASUS:\nno tunnel, no internet'),
    ('03.0-watchdog-configuration.png', '04.png', 'Dead tunnels rebuilt, and an email to say so'),
    ('04.7-dns-options.png', '05.png', 'Every router DNS option,\nset from your phone'),
    ('06.05-router-dns-routing.png', '06.png', 'See exactly where your DNS goes'),
    ('05.02-router-log-guard.png', '07.png', 'Every check logged: see it working'),
    ('01.0-standalone-config.png', '08.png', 'WireGuard configs for any device'),
]


# The same captions in each other language of lib/l10n/languages.json, in SHOTS' order, for its listings (ID-1080).
CAPTIONS = {'de': [
    'Jedes Gerät mit eigenem VPN',
    'Gerät antippen. VPN wählen. Fertig.',
    'Kill-Switch für die\nWerksfirmware von ASUS:\nkein Tunnel, kein Internet',
    'Ausgefallene Tunnel neu aufgebaut,\nund eine E-Mail darüber',
    'Alle DNS-Optionen des Routers,\nper Telefon eingestellt',
    'Sehen Sie genau, wohin Ihr DNS geht',
    'Jede Prüfung protokolliert:\nsehen Sie, dass es läuft',
    'WireGuard-Konfigurationen für jedes Gerät',
], 'es': [
    'Cada dispositivo, su propia VPN',
    'Toca un dispositivo. Elige una VPN. Listo.',
    'Corte de seguridad para el\nfirmware de fábrica de ASUS:\nsin túnel, no hay internet',
    'Los túneles caídos se rehacen, y un correo te avisa',
    'Todas las opciones DNS del router,\ndesde tu teléfono',
    'Mira exactamente por dónde va tu DNS',
    'Cada revisión queda registrada: míralo funcionar',
    'Configuraciones WireGuard para cualquier dispositivo',
], 'fr': [
    'Chaque appareil, son propre VPN',
    'Touchez un appareil. Choisissez un VPN. C’est fait.',
    'Coupe-circuit pour le\nfirmware d’usine ASUS :\nsans tunnel, pas d’Internet',
    'Tunnels tombés refaits, et un e-mail pour le dire',
    'Toutes les options DNS du routeur,\ndepuis votre téléphone',
    'Voyez exactement par où passe votre DNS',
    'Chaque vérification journalisée : voyez-la marcher',
    'Des configurations WireGuard pour tout appareil',
], 'nl': [
    'Elk apparaat met een eigen VPN',
    'Tik op een apparaat. Kies een VPN. Klaar.',
    'Een kill switch voor de\nfabrieksfirmware van ASUS:\ngeen tunnel, geen internet',
    'Uitgevallen tunnels opnieuw opgebouwd,\nen een e-mail daarover',
    'Alle DNS-opties van de router,\ningesteld met uw telefoon',
    'Zie precies waar uw DNS naartoe gaat',
    'Elke controle vastgelegd:\nzie dat het werkt',
    'WireGuard-configuraties voor elk apparaat',
], 'ar': [
    'لكل جهاز شبكة VPN خاصة به',
    'اضغط على جهاز. اختر VPN. انتهى.',
    'مفتاح قطع لبرنامج\nASUS الثابت الأصلي:\nلا نفق، لا إنترنت',
    'إعادة بناء الأنفاق المتعطلة،\nورسالة بريد تخبرك',
    'كل خيارات DNS في الراوتر،\nتُضبط من هاتفك',
    'اعرف بالضبط إلى أين يذهب DNS',
    'كل فحص مُسجَّل:\nشاهده وهو يعمل',
    'ملفات تكوين WireGuard لأي جهاز',
], 'zh': [
    '每台设备，各有自己的 VPN',
    '点按设备。选择 VPN。完成。',
    'ASUS 原厂固件的断网开关：\n没有隧道，就没有网络',
    '失效的隧道自动重建，\n并发邮件告知',
    '路由器的全部 DNS 选项，\n用手机即可设置',
    '看清您的 DNS 究竟走哪条路',
    '每次检查都有记录：\n看得见它在工作',
    '适用于任何设备的\nWireGuard 配置',
], 'zh_Hant': [
    '每台裝置，各有自己的 VPN',
    '點一下裝置。選擇 VPN。完成。',
    'ASUS 原廠韌體的斷網開關：\n沒有通道，就沒有網路',
    '失效的通道自動重建，\n並寄電子郵件通知您',
    '路由器的全部 DNS 選項，\n用手機就能設定',
    '看清楚您的 DNS 究竟走哪條路',
    '每次檢查都有記錄：\n看得到它在運作',
    '適用於任何裝置的\nWireGuard 設定',
], 'it': [
    'Ogni dispositivo, la sua VPN',
    'Tocca un dispositivo. Scegli una VPN. Fatto.',
    'Un kill switch per ASUS di fabbrica:\nniente tunnel, niente internet',
    'Tunnel caduti ricostruiti e un\'email per avvisarti',
    'Ogni opzione DNS del router,\nimpostata dal telefono',
    'Vedi esattamente dove finiscono le tue richieste DNS',
    'Ogni controllo nel registro: verifica che funzioni',
    'Configurazioni WireGuard per ogni dispositivo',
], 'ja': [
    'すべてのデバイスに、それぞれの VPN',
    'デバイスをタップし、VPN を選んで完了。',
    '純正 ASUS のキルスイッチ:\nトンネルがなければ、インターネットなし',
    '障害トンネルを再構築、メールでお知らせ',
    'ルーターの DNS オプションをすべて、\nスマートフォンから設定',
    'DNS の行き先を正確に確認',
    'すべてのチェックを記録、動作を確認',
    'どのデバイスにも WireGuard 設定を',
], 'pt': [
    'Cada dispositivo, sua própria VPN',
    'Toque em um dispositivo. Escolha uma VPN. Pronto.',
    'Um kill switch para o ASUS de fábrica:\nsem túnel, sem internet',
    'Túneis caídos reconstruídos, e um e-mail para avisar',
    'Todas as opções de DNS do roteador,\nconfiguradas pelo celular',
    'Veja exatamente para onde vai o seu DNS',
    'Cada verificação registrada: veja funcionando',
    'Configurações WireGuard para qualquer dispositivo',
], 'ru': [
    'У каждого устройства свой VPN',
    'Нажмите на устройство. Выберите VPN. Готово.',
    'Kill Switch для ASUS с заводской прошивкой:\nнет туннеля, нет интернета',
    'Упавшие туннели пересоздаются, и приходит уведомление по почте',
    'Все параметры DNS роутера\nзадаются с телефона',
    'Смотрите, куда идут ваши DNS-запросы',
    'Каждая проверка записана в журнал: видно, что работает',
    'Конфигурации WireGuard для любого устройства',
]}


def other_folders():
    """The folder under play-store/ and app-store/ of each language but English."""
    with open(os.path.join(ROOT, 'lib', 'l10n', 'languages.json'), encoding='utf-8') as f:
        return [l['storeFolder'] for l in json.load(f).values() if l['storeFolder']]


def store_folder(store, language):
    return os.path.join(ROOT, store, language, 'screenshots')


# Each language: its folder, where its phone and tablet screens come from, and its captions.
LANGUAGES = [
    ('', os.path.join(ROOT, 'images'), os.path.join(OUT, 'tablet-source'), [caption for _, _, caption in SHOTS]),
    *((folder, os.path.join(ROOT, 'images', folder), os.path.join(store_folder('play-store', folder), 'tablet-source'),
       CAPTIONS[folder]) for folder in other_folders()),
]


# Noto Sans has no Chinese: captions with Chinese in them take a font that does (ID-1124).
CJK_FONT_CANDIDATES = [
    'C:/Windows/Fonts/msyhbd.ttc',
    '/System/Library/Fonts/PingFang.ttc',
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc',
]


# Japanese draws many of the same characters its own way, and has letters of its own, the kana, that tell it from Chinese.
JAPANESE_FONT_CANDIDATES = [
    'C:/Windows/Fonts/YuGothB.ttc',
    '/System/Library/Fonts/ヒラギノ角ゴシック W7.ttc',
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc',
]


def caption_font(caption, font_file):
    if not any('\u3040' <= c <= '\u9fff' for c in caption):
        return font_file
    japanese = any('\u3040' <= c <= '\u30ff' for c in caption)
    for p in JAPANESE_FONT_CANDIDATES if japanese else CJK_FONT_CANDIDATES:
        if os.path.exists(p):
            return p
    sys.exit(f'No bold {"Japanese" if japanese else "Chinese"} font found.')


def font_path():
    for p in FONT_CANDIDATES:
        if p and os.path.exists(p):
            return p
    sys.exit('No bold sans font found: set PLAY_SHOT_FONT to a .ttf file.')


def wrap(text, width_of, width):
    """The fewest lines that fit, then the most even split across them: no word left on its own. A line can end at a space or
    after a Japanese comma, since Japanese has few spaces (ID-1352)."""
    words = re.split('(?<=[ 、])', text)
    n = len(words)

    def fits(line):
        return width_of(line) <= width

    for count in range(1, n + 1):
        best, best_cost = None, None

        def split(start, left, acc):
            nonlocal best, best_cost
            if left == 1:
                line = ''.join(words[start:]).strip()
                if not fits(line):
                    return
                lines = acc + [line]
                widths = [width_of(l) for l in lines]
                cost = max(widths) - min(widths)
                if best_cost is None or cost < best_cost:
                    best, best_cost = lines, cost
                return
            for end in range(start + 1, n - left + 2):
                line = ''.join(words[start:end]).strip()
                if not fits(line):
                    break
                split(end, left - 1, acc + [line])

        split(0, count, [])
        if best:
            return best
    return [text]


def background(W, H):
    im = Image.new('RGB', (W, H), BG_TOP)
    d = ImageDraw.Draw(im)
    for y in range(H):
        t = y / (H - 1)
        d.line([(0, y), (W, y)], fill=tuple(round(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t) for i in range(3)))
    # A soft teal glow behind the phone, so the dark screenshot doesn't sink into the dark page.
    glow = Image.new('L', (W, H), 0)
    ImageDraw.Draw(glow).ellipse([W * 0.1, H * 0.35, W * 0.9, H * 1.05], fill=70)
    glow = glow.filter(ImageFilter.GaussianBlur(160 * W / 1080))
    im.paste(Image.new('RGB', (W, H), TEAL), (0, 0), glow.point(lambda v: v * 0.35))
    return im


def rounded(im, radius):
    mask = Image.new('L', im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, im.width - 1, im.height - 1], radius, fill=255)
    return mask


def bezel(shot, pad):
    """A tablet's status bar runs to the screen's corner, so a rounded frame would clip its clock.
    Widen the screenshot by its own edge pixels, and round the corners of that instead."""
    w, h = shot.size
    out = Image.new('RGB', (w + 2 * pad, h + 2 * pad))
    out.paste(shot, (pad, pad))
    out.paste(shot.crop((0, 0, w, 1)).resize((w, pad)), (pad, 0))
    out.paste(shot.crop((0, h - 1, w, h)).resize((w, pad)), (pad, h + pad))
    out.paste(out.crop((pad, 0, pad + 1, h + 2 * pad)).resize((pad, h + 2 * pad)), (0, 0))
    out.paste(out.crop((w + pad - 1, 0, w + pad, h + 2 * pad)).resize((pad, h + 2 * pad)), (w + pad, 0))
    return out


def build(src, caption, font_file, dst, W, H):
    k = W / 1080
    im = background(W, H)
    d = ImageDraw.Draw(im)

    # The caption: large, centred, at most three lines. A caption with its own line breaks keeps
    # them, and the type shrinks until each line fits.
    size = round(76 * k)
    arabic = arabic_text.has_arabic(caption)

    def width_of(line):
        return arabic_text.width(line, size) if arabic else d.textlength(line, font=font)

    while True:
        font = ImageFont.truetype(caption_font(caption, font_file), size)
        if '\n' in caption:
            lines = caption.split('\n')
            if all(width_of(l) <= W - 150 * k for l in lines) or size <= round(52 * k):
                break
        else:
            lines = wrap(caption, width_of, W - 150 * k)
            if (len(lines) <= 3 and all(width_of(l) <= W - 150 * k for l in lines)) or size <= round(52 * k):
                break
        size -= 2
    # Smaller than that is hard to read, so a line of its own that still runs off is broken once more.
    lines = [part for l in lines for part in ([l] if width_of(l) <= W - 40 * k else wrap(l, width_of, W - 150 * k))]
    if any(width_of(l) > W - 40 * k for l in lines):
        sys.exit(f'STOP: this caption is too wide for its picture, so it needs a line break: {caption!r}')
    pitch = round(size * 1.22)
    top = round(120 * k)
    for i, line in enumerate(lines):
        x = (W - width_of(line)) / 2
        if arabic:
            arabic_text.draw(im, x, top + i * pitch + pitch / 2, line, size, WHITE)
        else:
            d.text((x, top + i * pitch), line, font=font, fill=WHITE)
    caption_bottom = top + len(lines) * pitch
    # A short teal rule under the caption, the app's accent.
    d.rounded_rectangle([W / 2 - 40 * k, caption_bottom + 28 * k, W / 2 + 40 * k, caption_bottom + 36 * k], 4 * k, fill=TEAL)

    # The screenshot, scaled to the space left, with rounded corners, a border and a shadow.
    shot = Image.open(src).convert('RGB')
    if shot.width / shot.height >= 0.55:
        shot = bezel(shot, round(shot.width * 0.03))
    avail_top = caption_bottom + round(90 * k)
    avail_h = H - avail_top - round(70 * k)
    scale = min(avail_h / shot.height, (W - 160 * k) / shot.width)
    sw, sh = round(shot.width * scale), round(shot.height * scale)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    x, y = (W - sw) // 2, avail_top
    # A phone's corners are rounder than a tablet's; too round, and they clip the status bar's clock.
    radius = round(sw * (0.06 if shot.width / shot.height < 0.55 else 0.025))

    shadow = Image.new('L', (W, H), 0)
    ImageDraw.Draw(shadow).rounded_rectangle([x, y + round(18 * k), x + sw, y + sh + round(18 * k)], radius, fill=170)
    shadow = shadow.filter(ImageFilter.GaussianBlur(28 * k))
    im.paste(Image.new('RGB', (W, H), (0, 0, 0)), (0, 0), shadow)

    im.paste(shot, (x, y), rounded(shot, radius))
    ImageDraw.Draw(im).rounded_rectangle([x - 2, y - 2, x + sw + 1, y + sh + 1], radius + 2, outline=BORDER, width=max(3, round(3 * k)))

    # Written aside, then moved into place, patiently: on Windows another program can hold the file for a moment.
    tmp = dst + '.tmp.png'
    im.save(tmp, optimize=True)
    patient_save.patiently(lambda: os.replace(tmp, dst), wait=10)
    return os.path.getsize(dst)


def main(only=()):
    font_file = font_path()
    for language, phones, tablets, captions in LANGUAGES:
        out_root = store_folder('play-store', language)
        for folder, prefix, w, h, source in SETS:
            out = os.path.join(out_root, folder)
            os.makedirs(out, exist_ok=True)
            for n, ((phone, tablet, _), caption) in enumerate(zip(SHOTS, captions, strict=True), start=1):
                if only and n not in only:
                    continue
                src = os.path.join(phones, phone) if source == 'images' else os.path.join(tablets, tablet)
                dst = os.path.join(out, f'{prefix}-{n:02d}.png')
                size = build(src, caption, font_file, dst, w, h)
                shown = os.path.relpath(dst, ROOT).replace(os.sep, '/')
                print(f'{shown}  {w}x{h}  {size / 1_000_000:.1f} MB  "{caption.replace(chr(10), " / ")}"')


if __name__ == '__main__':
    main([int(n) for n in sys.argv[1:]])
