#!/usr/bin/env python3
"""
TvGo Channel Verifier & Curated Dataset Builder
Self-contained updater: fetches latest open IPTV playlists from mahvareh-online,
freetvgarden-data-v2, iptv-org, Free-TV/IPTV, DarkNamaTv/FaTv, persiana-tv-epg,
and Efeisot/iptv; live-tests every candidate stream (master/media playlist +
actual media segment + CORS); and writes verified country-grouped JSON for
both the GitHub Pages web app and the native macOS app.
"""

import concurrent.futures
import json
import os
import re
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import defaultdict

try:
    import certifi
    CA_FILE = certifi.where()
except ImportError:
    CA_FILE = None

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_WEB_JSON = os.path.join(ROOT_DIR, "docs", "data", "channels.json")
OUT_MAC_JSON = os.path.join(ROOT_DIR, "macos", "TvGo", "Resources", "channels.json")
OUT_ANDROID_JSON = os.path.join(ROOT_DIR, "android", "app", "src", "main", "assets", "channels.json")

MAX_PER_COUNTRY_CANDIDATES = 40
MAX_PER_COUNTRY_VERIFIED = 25
EXPANDED_COUNTRIES = {"IR", "TR", "US", "GB", "AU", "DE", "IT", "FR", "CA"}
MAX_EXPANDED_CANDIDATES = 2500
MAX_EXPANDED_VERIFIED = 2500
TIMEOUT_SEC = 5.5
WORKERS = 96

ADULT_KEYWORDS = {"xxx", "adult", "porn", "18+", "erotic", "sex"}
BLOCKED_DOMAINS = {"youtube.com", "www.youtube.com", "youtube-nocookie.com", "youtu.be", "tamashaland.com"}

COUNTRY_NAMES = {
    "AD": ("Andorra", "🇦🇩"), "AE": ("United Arab Emirates", "🇦🇪"), "AF": ("Afghanistan", "🇦🇫"),
    "AG": ("Antigua & Barbuda", "🇦🇬"), "AL": ("Albania", "🇦🇱"), "AM": ("Armenia", "🇦🇲"),
    "AO": ("Angola", "🇦🇴"), "AR": ("Argentina", "🇦🇷"), "AT": ("Austria", "🇦🇹"),
    "AU": ("Australia", "🇦🇺"), "AW": ("Aruba", "🇦🇼"), "AZ": ("Azerbaijan", "🇦🇿"),
    "BA": ("Bosnia & Herzegovina", "🇧🇦"), "BB": ("Barbados", "🇧🇧"), "BD": ("Bangladesh", "🇧🇩"),
    "BE": ("Belgium", "🇧🇪"), "BF": ("Burkina Faso", "🇧🇫"), "BG": ("Bulgaria", "🇧🇬"),
    "BH": ("Bahrain", "🇧🇭"), "BJ": ("Benin", "🇧🇯"), "BO": ("Bolivia", "🇧🇴"),
    "BR": ("Brazil", "🇧🇷"), "BS": ("Bahamas", "🇧🇸"), "BY": ("Belarus", "🇧🇾"),
    "CA": ("Canada", "🇨🇦"), "CD": ("DR Congo", "🇨🇩"), "CH": ("Switzerland", "🇨🇭"),
    "CI": ("Côte d'Ivoire", "🇨🇮"), "CL": ("Chile", "🇨🇱"), "CM": ("Cameroon", "🇨🇲"),
    "CN": ("China", "🇨🇳"), "CO": ("Colombia", "🇨🇴"), "CR": ("Costa Rica", "🇨🇷"),
    "CU": ("Cuba", "🇨🇺"), "CY": ("Cyprus", "🇨🇾"), "CZ": ("Czechia", "🇨🇿"),
    "DE": ("Germany", "🇩🇪"), "DK": ("Denmark", "🇩🇰"), "DO": ("Dominican Republic", "🇩🇴"),
    "DZ": ("Algeria", "🇩🇿"), "EC": ("Ecuador", "🇪🇨"), "EE": ("Estonia", "🇪🇪"),
    "EG": ("Egypt", "🇪🇬"), "ER": ("Eritrea", "🇪🇷"), "ES": ("Spain", "🇪🇸"),
    "ET": ("Ethiopia", "🇪🇹"), "FI": ("Finland", "🇫🇮"), "FR": ("France", "🇫🇷"),
    "GB": ("United Kingdom", "🇬🇧"), "GE": ("Georgia", "🇬🇪"), "GH": ("Ghana", "🇬🇭"),
    "GR": ("Greece", "🇬🇷"), "GT": ("Guatemala", "🇬🇹"), "HK": ("Hong Kong", "🇭🇰"),
    "HN": ("Honduras", "🇭🇳"), "HR": ("Croatia", "🇭🇷"), "HT": ("Haiti", "🇭🇹"),
    "HU": ("Hungary", "🇭🇺"), "ID": ("Indonesia", "🇮🇩"), "IE": ("Ireland", "🇮🇪"),
    "IL": ("Israel", "🇮🇱"), "IN": ("India", "🇮🇳"), "IQ": ("Iraq", "🇮🇶"),
    "IR": ("Iran", "🇮🇷"), "IS": ("Iceland", "🇮🇸"), "IT": ("Italy", "🇮🇹"),
    "JM": ("Jamaica", "🇯🇲"), "JO": ("Jordan", "🇯🇴"), "JP": ("Japan", "🇯🇵"),
    "KE": ("Kenya", "🇰🇪"), "KG": ("Kyrgyzstan", "🇰🇬"), "KH": ("Cambodia", "🇰🇭"),
    "KR": ("South Korea", "🇰🇷"), "KW": ("Kuwait", "🇰🇼"), "KZ": ("Kazakhstan", "🇰🇿"),
    "LA": ("Laos", "🇱🇦"), "LB": ("Lebanon", "🇱🇧"), "LK": ("Sri Lanka", "🇱🇰"),
    "LT": ("Lithuania", "🇱🇹"), "LU": ("Luxembourg", "🇱🇺"), "LV": ("Latvia", "🇱🇻"),
    "LY": ("Libya", "🇱🇾"), "MA": ("Morocco", "🇲🇦"), "MD": ("Moldova", "🇲🇩"),
    "ME": ("Montenegro", "🇲🇪"), "MK": ("North Macedonia", "🇲🇰"), "MM": ("Myanmar", "🇲🇲"),
    "MN": ("Mongolia", "🇲🇳"), "MO": ("Macau", "🇲🇴"), "MT": ("Malta", "🇲🇹"),
    "MX": ("Mexico", "🇲🇽"), "MY": ("Malaysia", "🇲🇾"), "MZ": ("Mozambique", "🇲🇿"),
    "NG": ("Nigeria", "🇳🇬"), "NI": ("Nicaragua", "🇳🇮"), "NL": ("Netherlands", "🇳🇱"),
    "NO": ("Norway", "🇳🇴"), "NP": ("Nepal", "🇳🇵"), "NZ": ("New Zealand", "🇳🇿"),
    "OM": ("Oman", "🇴🇲"), "PA": ("Panama", "🇵🇦"), "PE": ("Peru", "🇵🇪"),
    "PH": ("Philippines", "🇵🇭"), "PK": ("Pakistan", "🇵🇰"), "PL": ("Poland", "🇵🇱"),
    "PR": ("Puerto Rico", "🇵🇷"), "PS": ("Palestine", "🇵🇸"), "PT": ("Portugal", "🇵🇹"),
    "PY": ("Paraguay", "🇵🇾"), "QA": ("Qatar", "🇶🇦"), "RO": ("Romania", "🇷🇴"),
    "RS": ("Serbia", "🇷🇸"), "RU": ("Russia", "🇷🇺"), "SA": ("Saudi Arabia", "🇸🇦"),
    "SD": ("Sudan", "🇸🇩"), "SE": ("Sweden", "🇸🇪"), "SG": ("Singapore", "🇸🇬"),
    "SI": ("Slovenia", "🇸🇮"), "SK": ("Slovakia", "🇸🇰"), "SN": ("Senegal", "🇸🇳"),
    "SO": ("Somalia", "🇸🇴"), "SV": ("El Salvador", "🇸🇻"), "SY": ("Syria", "🇸🇾"),
    "TH": ("Thailand", "🇹🇭"), "TJ": ("Tajikistan", "🇹🇯"), "TN": ("Tunisia", "🇹🇳"),
    "TR": ("Turkey", "🇹🇷"), "TT": ("Trinidad & Tobago", "🇹🇹"), "TW": ("Taiwan", "🇹🇼"),
    "TZ": ("Tanzania", "🇹🇿"), "UA": ("Ukraine", "🇺🇦"), "UG": ("Uganda", "🇺🇬"),
    "US": ("United States", "🇺🇸"), "UY": ("Uruguay", "🇺🇾"), "UZ": ("Uzbekistan", "🇺🇿"),
    "VE": ("Venezuela", "🇻🇪"), "VN": ("Vietnam", "🇻🇳"), "YE": ("Yemen", "🇾🇪"),
    "ZA": ("South Africa", "🇿🇦"), "ZW": ("Zimbabwe", "🇿🇼"),
}

SSL_CTX = ssl.create_default_context(cafile=CA_FILE) if CA_FILE else ssl.create_default_context()
SSL_CTX.check_hostname = True
SSL_CTX.verify_mode = ssl.CERT_REQUIRED


def normalize_country(code: str) -> str:
    code = (code or "").strip().upper()
    return "GB" if code == "UK" else code


def country_flag(code: str) -> str:
    if code in COUNTRY_NAMES:
        return COUNTRY_NAMES[code][1]
    if len(code) == 2 and code.isalpha():
        return "".join(chr(0x1F1E6 + ord(c) - ord("A")) for c in code)
    return "🌍"


def country_name(code: str) -> str:
    return COUNTRY_NAMES[code][0] if code in COUNTRY_NAMES else code


def normalize_group(g: str) -> str:
    g = (g or "").strip()
    if not g or g.lower() in {"undefined", "other", "none"}:
        return "General"
    mapping = {
        "اخبار": "News",
        "سرگرمی": "Entertainment",
        "فیلم و سریال": "Movies",
        "فیلم": "Movies",
        "ورزشی": "Sports",
        "ورزش": "Sports",
        "موزیک": "Music",
        "موسیقی": "Music",
        "کودک": "Kids",
        "مستند": "Documentary",
        "مذهبی": "Religious",
        "افغانستان": "General",
        "ترکی": "General",
        "شبکه های جم": "Entertainment",
        "ulusal": "General",
        "haber": "News",
        "spor": "Sports",
        "müzik": "Music",
        "muzik": "Music",
        "çocuk": "Kids",
        "cocuk": "Kids",
        "sinema": "Movies",
        "film": "Movies",
        "belgesel": "Documentary",
        "eğlence": "Entertainment",
        "eglence": "Entertainment",
        "dini": "Religious",
        "yerel": "Local",
    }
    if g in mapping:
        return mapping[g]
    if g.lower() in mapping:
        return mapping[g.lower()]
    first = g.split(";")[0].strip()
    return first[:28] if first else "General"


def is_clean_candidate(name: str, group: str, url: str) -> bool:
    if not url or not url.startswith("https://"):
        return False
    parsed = urllib.parse.urlparse(url)
    host = (parsed.hostname or "").lower()
    if not host or any(b in host for b in BLOCKED_DOMAINS):
        return False
    combined = f"{name} {group}".lower()
    if any(kw in combined for kw in ADULT_KEYWORDS):
        return False
    return True


def fetch_text(url: str, timeout: float = 15.0) -> str:
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": "TvGo-ChannelUpdater/1.0 (+https://github.com/alexjmoore83-spec/TvGo)",
            "Accept": "*/*",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout, context=SSL_CTX) as resp:
        return resp.read().decode("utf-8", errors="replace")


def parse_m3u_text(text: str, default_country: str, default_language: str = ""):
    items = []
    lines = [l.strip() for l in text.splitlines()]
    meta = None
    for line in lines:
        if line.startswith("#EXTINF"):
            logo_m = re.search(r'tvg-logo="([^"]*)"', line)
            group_m = re.search(r'group-title="([^"]*)"', line)
            country_m = re.search(r'tvg-country="([^"]*)"', line)
            lang_m = re.search(r'tvg-language="([^"]*)"', line)
            name = line.split(",")[-1].strip()
            meta = {
                "name": name,
                "logo": logo_m.group(1) if logo_m else "",
                "group": group_m.group(1) if group_m else "General",
                "country": normalize_country(country_m.group(1) if country_m else default_country),
                "language": (lang_m.group(1) if lang_m else "") or default_language,
            }
        elif line and not line.startswith("#") and meta:
            meta["url"] = line
            items.append(meta)
            meta = None
    return items


def load_candidates():
    seen_urls = set()
    by_country = defaultdict(list)

    def add_item(item, priority_boost=0):
        url = (item.get("url") or "").strip()
        name = (item.get("name") or "").strip()
        country = normalize_country(item.get("country", ""))
        group = normalize_group(item.get("group", ""))
        logo = (item.get("logo") or "").strip()
        if logo and not logo.startswith("https://"):
            logo = ""
        if not country or len(country) != 2 or not name:
            return
        if not is_clean_candidate(name, group, url):
            return
        if url in seen_urls:
            return
        seen_urls.add(url)

        score = priority_boost
        if logo:
            score += 3
        if group in {"News", "Movies", "Sports", "Entertainment", "Documentary", "Kids", "Music", "General"}:
            score += 2
        if "m3u8" in url.lower():
            score += 1
        by_country[country].append({
            "name": name,
            "country": country,
            "group": group,
            "language": (item.get("language") or "").strip(),
            "logo": logo,
            "url": url,
            "_score": score,
        })

    print("Fetching fresh upstream channel lists...", flush=True)

    # 1. mahvareh-online curated lists
    for fn in ["persian-channels.json", "persiana-channels.json"]:
        url = f"https://raw.githubusercontent.com/mahvareh-online/mahvareh-online/main/data/{fn}"
        try:
            data = json.loads(fetch_text(url))
            for ch in data.get("playable", []):
                ch_copy = dict(ch)
                ch_copy["country"] = "IR"
                ch_copy["language"] = "Persian"
                add_item(ch_copy, priority_boost=10 if ch.get("cors") == "*" else 4)
        except Exception as e:
            print(f"  Warning: failed to fetch {fn}: {e}", flush=True)

    mahvareh_m3us = [
        ("https://raw.githubusercontent.com/mahvareh-online/mahvareh-online/main/web/darknama.m3u", "IR", "Persian", 8),
        ("https://raw.githubusercontent.com/mahvareh-online/mahvareh-online/main/web/darknama-alt.m3u", "IR", "Persian", 8),
        ("https://raw.githubusercontent.com/mahvareh-online/mahvareh-online/main/web/darknama-tr.m3u", "TR", "Turkish", 8),
        ("https://raw.githubusercontent.com/mahvareh-online/mahvareh-online/main/web/darknama-ar.m3u", "SA", "Arabic", 8),
    ]

    # 2. Expanded country sources (IR, TR, US, GB, AU, DE, IT, FR, CA) + freetvgarden custom
    extra_m3us = [
        ("https://raw.githubusercontent.com/Samhouston010/persiana-tv-epg/main/final.m3u", "IR", "Persian", 9),
        ("https://iptv-org.github.io/iptv/countries/ir.m3u", "IR", "Persian", 7),
        ("https://iptv-org.github.io/iptv/languages/fas.m3u", "IR", "Persian", 7),
        ("https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_iran.m3u8", "IR", "Persian", 8),
        ("https://iptv-org.github.io/iptv/countries/tr.m3u", "TR", "Turkish", 8),
        ("https://iptv-org.github.io/iptv/languages/tur.m3u", "TR", "Turkish", 7),
        ("https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_turkey.m3u8", "TR", "Turkish", 8),
        ("https://raw.githubusercontent.com/Efeisot/iptv/main/Ulusal_Yerel.m3u", "TR", "Turkish", 7),
        ("https://iptv-org.github.io/iptv/countries/us.m3u", "US", "English", 7),
        ("https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_usa.m3u8", "US", "English", 8),
        ("https://iptv-org.github.io/iptv/countries/uk.m3u", "GB", "English", 7),
        ("https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_uk.m3u8", "GB", "English", 8),
        ("https://iptv-org.github.io/iptv/countries/au.m3u", "AU", "English", 7),
        ("https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_australia.m3u8", "AU", "English", 8),
        ("https://iptv-org.github.io/iptv/countries/de.m3u", "DE", "German", 7),
        ("https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_germany.m3u8", "DE", "German", 8),
        ("https://iptv-org.github.io/iptv/countries/it.m3u", "IT", "Italian", 7),
        ("https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_italy.m3u8", "IT", "Italian", 8),
        ("https://iptv-org.github.io/iptv/countries/fr.m3u", "FR", "French", 7),
        ("https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_france.m3u8", "FR", "French", 8),
        ("https://iptv-org.github.io/iptv/countries/ca.m3u", "CA", "English", 7),
        ("https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_canada.m3u8", "CA", "English", 8),
        ("https://raw.githubusercontent.com/abhijeet620380/freetvgarden-data-v2/main/custom-channels/india-custom.m3u", "IN", "Hindi", 8),
    ]

    for url, ccode, lang, boost in mahvareh_m3us + extra_m3us:
        try:
            txt = fetch_text(url)
            for ch in parse_m3u_text(txt, ccode, lang):
                ch["country"] = ccode
                add_item(ch, priority_boost=boost)
        except Exception as e:
            print(f"  Warning: failed to fetch {url}: {e}", flush=True)

    # 3. DarkNamaTv/FaTv channels.json
    try:
        fatv = json.loads(fetch_text("https://raw.githubusercontent.com/DarkNamaTv/FaTv/main/data/channels.json"))
        for ch in fatv.get("channels", []):
            base_name = (ch.get("channel_name_en") or ch.get("channel_name") or "").strip()
            persian_name = (ch.get("channel_name") or "").strip()
            display_name = (
                f"{persian_name} ({base_name})"
                if persian_name and base_name and persian_name != base_name
                else (persian_name or base_name)
            )
            logo = (ch.get("channel_image") or "").strip()
            group = ch.get("category_name_en") or ch.get("category_name") or "General"
            if ch.get("channel_url"):
                add_item({
                    "name": display_name,
                    "country": "IR",
                    "group": group,
                    "language": "Persian",
                    "logo": logo,
                    "url": ch["channel_url"],
                }, priority_boost=8)
            for idx, src in enumerate(ch.get("sources") or []):
                s_url = (src.get("channel_url") or "").strip()
                if s_url.startswith("https://"):
                    add_item({
                        "name": f"{display_name} [Alt {idx + 1}]",
                        "country": "IR",
                        "group": group,
                        "language": "Persian",
                        "logo": logo,
                        "url": s_url,
                    }, priority_boost=5)
    except Exception as e:
        print(f"  Warning: failed to fetch FaTv channels.json: {e}", flush=True)

    # 4. freetvgarden-data-v2 status.json (global 180+ countries)
    try:
        st = json.loads(fetch_text("https://raw.githubusercontent.com/abhijeet620380/freetvgarden-data-v2/main/iptv/status.json", timeout=30.0))
        for ch in st:
            if ch.get("status") == "live":
                add_item(ch, priority_boost=2)
    except Exception as e:
        print(f"  Warning: failed to fetch freetvgarden status.json: {e}", flush=True)

    # Sort and cap candidates per country (expanded cap for target countries)
    candidates = []
    for ccode, lst in sorted(by_country.items()):
        lst.sort(key=lambda x: (-x["_score"], x["name"]))
        cap = MAX_EXPANDED_CANDIDATES if ccode in EXPANDED_COUNTRIES else MAX_PER_COUNTRY_CANDIDATES
        candidates.extend(lst[:cap])
    return candidates


def fetch_url(url: str, max_bytes: int = 131072, method: str = "GET", headers_extra=None):
    headers = {
        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
        "Origin": "https://alexjmoore83-spec.github.io",
        "Accept": "*/*",
    }
    if headers_extra:
        headers.update(headers_extra)
    req = urllib.request.Request(url, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=TIMEOUT_SEC, context=SSL_CTX) as resp:
        status = resp.status
        hdrs = {k.lower(): v for k, v in resp.headers.items()}
        body = b"" if method == "HEAD" else resp.read(max_bytes)
        final_url = resp.geturl()
        return status, hdrs, body, final_url


def check_cors(hdrs: dict) -> bool:
    acao = hdrs.get("access-control-allow-origin", "").strip()
    return acao == "*" or "alexjmoore83-spec.github.io" in acao


def extract_variant_or_segment(playlist_text: str, base_url: str):
    lines = [l.strip() for l in playlist_text.splitlines() if l.strip()]
    is_master = any(l.startswith("#EXT-X-STREAM-INF") for l in lines)
    if is_master:
        for i, l in enumerate(lines):
            if l.startswith("#EXT-X-STREAM-INF"):
                for j in range(i + 1, len(lines)):
                    if not lines[j].startswith("#"):
                        return "variant", urllib.parse.urljoin(base_url, lines[j])
        return "none", None

    for l in lines:
        if l.startswith("#EXT-X-MAP:"):
            m = re.search(r'URI="([^"]+)"', l)
            if m:
                return "segment", urllib.parse.urljoin(base_url, m.group(1))
    for i, l in enumerate(lines):
        if l.startswith("#EXTINF"):
            for j in range(i + 1, len(lines)):
                if not lines[j].startswith("#"):
                    return "segment", urllib.parse.urljoin(base_url, lines[j])
    return "none", None


def verify_channel(ch: dict):
    url = ch["url"]
    try:
        status, hdrs, body, final_url = fetch_url(url)
        if status != 200:
            return None
        text = body.decode("utf-8", errors="replace")
        if "#EXTM3U" not in text:
            return None
        cors_ok = check_cors(hdrs)

        kind, next_url = extract_variant_or_segment(text, final_url)
        if kind == "none" or not next_url:
            return None

        if kind == "variant":
            if not next_url.startswith("https://"):
                return None
            v_status, v_hdrs, v_body, v_final = fetch_url(next_url)
            if v_status != 200:
                return None
            v_text = v_body.decode("utf-8", errors="replace")
            if "#EXTM3U" not in v_text:
                return None
            cors_ok = cors_ok and check_cors(v_hdrs)
            kind, next_url = extract_variant_or_segment(v_text, v_final)
            if kind != "segment" or not next_url:
                return None

        if not next_url.startswith("https://"):
            return None

        s_status, s_hdrs, s_body, _ = fetch_url(
            next_url, max_bytes=2048, headers_extra={"Range": "bytes=0-2047"}
        )
        if s_status not in (200, 206) or len(s_body) == 0:
            return None
        cors_ok = cors_ok and check_cors(s_hdrs)

        return {
            "id": re.sub(r"[^a-zA-Z0-9_-]+", "-", f"{ch['country'].lower()}-{ch['name'].lower()}").strip("-")[:64],
            "name": ch["name"],
            "country": ch["country"],
            "group": ch["group"],
            "language": ch["language"],
            "logo": ch["logo"],
            "url": url,
            "cors": cors_ok,
        }
    except Exception:
        return None


def main():
    t0 = time.time()
    candidates = load_candidates()
    if not candidates:
        print("Error: no candidates loaded; aborting to preserve existing catalog.", file=sys.stderr)
        sys.exit(1)

    print(f"Loaded {len(candidates)} candidate channels across countries. Starting live probe ({WORKERS} workers)...", flush=True)

    verified = []
    done = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=WORKERS) as ex:
        futures = [ex.submit(verify_channel, c) for c in candidates]
        for fut in concurrent.futures.as_completed(futures):
            done += 1
            res = fut.result()
            if res:
                verified.append(res)
            if done % 400 == 0 or done == len(candidates):
                print(f"  Probed {done}/{len(candidates)} — verified working: {len(verified)}", flush=True)

    if len(verified) < 100:
        print(f"Error: suspiciously low verified count ({len(verified)}); aborting overwrite.", file=sys.stderr)
        sys.exit(1)

    by_country = defaultdict(list)
    seen_names_per_country = defaultdict(set)
    verified.sort(key=lambda x: (not x["cors"], not bool(x["logo"]), x["name"]))
    for ch in verified:
        c = ch["country"]
        norm_name = ch["name"].lower()
        if norm_name in seen_names_per_country[c]:
            continue
        cap = MAX_EXPANDED_VERIFIED if c in EXPANDED_COUNTRIES else MAX_PER_COUNTRY_VERIFIED
        if len(by_country[c]) >= cap:
            continue
        seen_names_per_country[c].add(norm_name)
        by_country[c].append(ch)

    countries_meta = []
    final_channels = []
    for ccode in sorted(by_country.keys(), key=lambda c: (-len(by_country[c]), country_name(c))):
        chs = by_country[ccode]
        web_count = sum(1 for x in chs if x["cors"])
        countries_meta.append({
            "code": ccode,
            "name": country_name(ccode),
            "flag": country_flag(ccode),
            "count": len(chs),
            "webCount": web_count,
        })
        final_channels.extend(chs)

    used_ids = set()
    for idx, ch in enumerate(final_channels):
        base = ch["id"] or f"ch-{idx}"
        cid = base
        n = 2
        while cid in used_ids:
            cid = f"{base}-{n}"
            n += 1
        used_ids.add(cid)
        ch["id"] = cid

    payload = {
        "generatedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "totalChannels": len(final_channels),
        "webPlayableChannels": sum(1 for c in final_channels if c["cors"]),
        "totalCountries": len(countries_meta),
        "countries": countries_meta,
        "channels": final_channels,
    }

    for out_path in (OUT_WEB_JSON, OUT_MAC_JSON, OUT_ANDROID_JSON):
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))

    elapsed = time.time() - t0
    print(f"Done in {elapsed:.1f}s! Countries: {len(countries_meta)}, Total verified: {len(final_channels)}, Web-CORS verified: {payload['webPlayableChannels']}")


if __name__ == "__main__":
    main()
