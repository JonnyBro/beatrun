import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LOCALES = ROOT / "resource" / "localization"

# I only know these, warn only for the rest
COMPLETE = {"en", "ru"}

PLACEHOLDER = re.compile(r"%[-+0-9.]*[a-zA-Z%]")
# A key that ends with a dot is a prefix, the rest is added in code
USED_KEY = re.compile(r"""["'#](beatrun\.[\w.]+)["']""")

errors = 0


def report(level, path, line, message):
    global errors

    if level == "error":
        errors += 1

    print(f"::{level} file={path.relative_to(ROOT)},line={line}::{message}")


def read_locale(path):
    strings = {}

    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue

        key, separator, value = line.partition("=")
        key = key.strip()

        if not separator:
            report("error", path, number, "No '=' in the line")
        elif key in strings:
            report("error", path, number, f"Duplicate key {key}")
        else:
            strings[key] = (number, value)

    return strings


files = {
    path.parent.name: path for path in sorted(LOCALES.glob("*/beatrun.properties"))
}
locales = {lang: read_locale(path) for lang, path in files.items()}
absent = COMPLETE - locales.keys()

if absent:
    sys.exit(f"No locale files for: {', '.join(sorted(absent))}")

english = locales["en"]

for lang, strings in locales.items():
    path = files[lang]
    level = "error" if lang in COMPLETE else "warning"
    missing = [key for key in english if key not in strings]
    extra = [key for key in strings if key not in english]

    if lang in COMPLETE:
        for key in missing:
            report("error", path, 1, f"Missing key {key}")
    elif missing:
        report(
            "warning",
            path,
            1,
            f"{len(missing)} of {len(english)} keys are not translated",
        )

    if extra:
        report(
            level,
            path,
            strings[extra[0]][0],
            f"Keys that English doesn't have: {', '.join(extra)}",
        )

    for key, (number, value) in strings.items():
        if key in english and PLACEHOLDER.findall(value) != PLACEHOLDER.findall(
            english[key][1]
        ):
            report("error", path, number, f"Placeholders in {key} differ from English")

for folder in ("gamemodes", "lua"):
    for path in sorted((ROOT / folder).rglob("*.lua")):
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            for key in USED_KEY.findall(line):
                found = (
                    any(name.startswith(key) for name in english)
                    if key.endswith(".")
                    else key in english
                )

                if not found:
                    report("error", path, number, f"Unknown localization key {key}")

print(f"Checked {len(locales)} languages, errors: {errors}")
sys.exit(errors > 0)
