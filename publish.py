"""Puts MEF.ipa (made by ci.sh) into the AltStore source: phones with the source get an "Update" button.

    python publish.py "Что нового"

Before: raise MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml and run ci.sh.
Keys come from ../android/.r2.env, like for the Android releases.
"""
import hashlib, json, plistlib, re, subprocess, sys, time, zipfile
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
ipa = HERE / "MEF.ipa"
notes = sys.argv[1]
env = dict(re.findall(r"^\s*(\w+)\s*=\s*[\"']?(.*?)[\"']?\s*$", (HERE / "../android/.r2.env").read_text(encoding="utf8"), re.M))
folder = "liner-updates/ios/mef"
store = f"https://{env['R2_ACCOUNT_ID']}.r2.cloudflarestorage.com/{env['R2_BUCKET']}/{folder}"
public = f"{env['R2_PUBLIC_URL'].rstrip('/')}/{folder}"
source = public + "/altstore.json"


def curl(*args):
    # the keys go through stdin, not the command line
    auth = f'user = "{env["R2_ACCESS_KEY_ID"]}:{env["R2_SECRET_ACCESS_KEY"]}"\naws-sigv4 = "aws:amz:auto:s3"\n'
    subprocess.run(["curl", "-fsS", "-m", "300", "-K", "-", *args], input=auth.encode(), check=True)


def put(path, name, kind, cache):
    sha = hashlib.sha256(path.read_bytes()).hexdigest()
    curl("-H", f"x-amz-content-sha256: {sha}", "-H", f"Content-Type: {kind}", "-H", f"Cache-Control: {cache}", "-T", str(path), f"{store}/{name}")


def read(url):
    r = subprocess.run(["curl", "-sS", "-m", "120", "-w", "%{http_code}", f"{url}?t={int(time.time())}"], capture_output=True, check=True).stdout
    return int(r[-3:]), r[:-3]


with zipfile.ZipFile(ipa) as z:
    info = plistlib.loads(z.read("Payload/MEF.app/Info.plist"))
version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
status, old = read(source)
if status not in (200, 404):
    sys.exit(f"Источник ответил {status}, ничего не меняю")
was = json.loads(old)["apps"][0]["versions"] if status == 200 else []
if was and int(was[0]["buildVersion"]) >= int(build):
    sys.exit(f"В источнике уже сборка {was[0]['buildVersion']}. Подними CURRENT_PROJECT_VERSION в project.yml и собери заново.")

name = f"MEF-{build}.ipa"
put(ipa, name, "application/octet-stream", "public, max-age=31536000, immutable")
status, got = read(f"{public}/{name}")
if status != 200 or got != ipa.read_bytes():
    sys.exit("Файл не открывается по публичной ссылке, источник не трогаю")
put(HERE / "Resources/Assets.xcassets/AppIcon.appiconset/icon.png", "icon.png", "image/png", "public, max-age=86400")

data = {
    "name": "MEF Music", "subtitle": "Музыка без рекламы", "iconURL": f"{public}/icon.png", "tintColor": "#FF9ECF",
    "apps": [{
        "name": "MEF Music", "bundleIdentifier": info["CFBundleIdentifier"], "developerName": "mefmajor", "subtitle": "Волна, тексты по словам, комнаты",
        "localizedDescription": "Музыка из YouTube Music и SoundCloud, волна по твоему вкусу, тексты с подсветкой слов, загрузки и совместное прослушивание.",
        "iconURL": f"{public}/icon.png", "tintColor": "#FF9ECF", "category": "entertainment",
        "versions": [{
            "version": version, "buildVersion": build, "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "localizedDescription": notes,
            "downloadURL": f"{public}/{name}", "size": ipa.stat().st_size, "minOSVersion": info["MinimumOSVersion"],
        }],
        # what AltStore compares with the file: nothing special is asked for
        "appPermissions": {"entitlements": [], "privacy": {k: v for k, v in info.items() if k.endswith("UsageDescription")}},
    }],
    "news": [],
}
out = HERE / "build/altstore.json"
out.parent.mkdir(exist_ok=True)
out.write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf8")
# the file first, the source last: the phone never sees a version that is not there yet
put(out, "altstore.json", "application/json; charset=utf-8", "no-cache")
status, got = read(source)
if status != 200 or json.loads(got) != data:
    sys.exit("Источник не обновился")
for v in was:
    curl("-X", "DELETE", "-H", "x-amz-content-sha256: UNSIGNED-PAYLOAD", f"{store}/{v['downloadURL'].rsplit('/', 1)[1]}")
print(f"MEF {version} ({build}) в источнике:\n{source}")
