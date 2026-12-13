"""Localized site content packs for ja, zh-hant, ko, de, fr, es."""
from importlib import import_module

EXTRA_LOCALE_MODULES = [
    ("ja", "locales.ja"),
    ("zh-hant", "locales.zh_hant"),
    ("ko", "locales.ko"),
    ("de", "locales.de"),
    ("fr", "locales.fr"),
    ("es", "locales.es"),
]


def load_extra_locales(SIZE: str, UPDATED: str, SHOTS: str, STORE_NAME: str = "") -> list[dict]:
    packs = []
    for code, mod_name in EXTRA_LOCALE_MODULES:
        mod = import_module(mod_name)
        pack = mod.get_locale(SIZE, UPDATED, SHOTS, STORE_NAME)
        if pack.get("code") != code:
            raise ValueError(f"Locale code mismatch in {mod_name}: {pack.get('code')} != {code}")
        packs.append(pack)
    return packs
