"""Puts MEF.ipa (made by ci.sh) on the download page mef.mefmajor.win: the iPhone button gives this very file.
It is put on the phone with Sideloadly. Nothing goes to AltStore any more (the user's word, 30.12.2026); the old
altstore.json stays as it is for those who still have it.

    python publish.py "Что нового"

Before: raise MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml and run ci.sh.
"""
import json, plistlib, sys, zipfile
from datetime import datetime, timezone

from r2 import HERE, KEEP, PUBLIC, delete, put, read

ipa = HERE / "MEF.ipa"
notes = sys.argv[1]

with zipfile.ZipFile(ipa) as z:
    info = plistlib.loads(z.read("Payload/MEF.app/Info.plist"))
version, build = info["CFBundleShortVersionString"], int(info["CFBundleVersion"])
status, old = read("version.json")
if status not in (200, 404):
    sys.exit(f"Хранилище ответило {status}, ничего не меняю")
was = json.loads(old) if status == 200 else None
if was and was["build"] >= build:
    sys.exit(f"На сайте уже сборка {was['build']}. Подними CURRENT_PROJECT_VERSION в project.yml и собери заново.")

name = f"MEF-{version}-{build}.ipa"
put(ipa, name, "application/octet-stream", KEEP)
status, got = read(name)
if status != 200 or got != ipa.read_bytes():
    sys.exit("Файл не открывается по публичной ссылке, сайт не трогаю")

data = {"version": version, "build": build, "minimumBuild": int(was["build"]) if was else 0, "url": f"{PUBLIC}/{name}", "size": ipa.stat().st_size, "notes": notes,
        "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")}
out = HERE / "build/version.json"
out.parent.mkdir(exist_ok=True)
out.write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf8")
# the file first, its card last: the page never offers a version that is not there yet
put(out, "version.json", "application/json; charset=utf-8", "no-cache")
status, got = read("version.json")
if status != 200 or json.loads(got) != data:
    sys.exit("Карточка версии не обновилась")
if was:
    delete(was["url"].rsplit("/", 1)[1])
print(f"MEF {version} ({build}) на сайте: https://mef.mefmajor.win/iphone")
