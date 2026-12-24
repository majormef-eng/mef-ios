"""Sends new search code to every phone without a new app: python publish-engine.py

Builds the engine, tries a search and an audio lookup from this computer, signs it and uploads it. The app
takes it on its next start, or at once when a track cannot be found (Sources/EngineUpdate.swift).
Raise API here and in EngineUpdate.swift when the engine starts to need something the old apps lack.
"""
import base64, hashlib, json, subprocess, sys

from r2 import HERE, KEEP, delete, put, read

API = 1
ROOT = HERE.parent
if "--as-is" not in sys.argv:
    subprocess.run(["node", "node_modules/vite/bin/vite.js", "build", "--config", "ios/web/vite.config.mjs", "--logLevel", "error"], cwd=ROOT, check=True)
engine = HERE / "Resources/engine/engine.js"
for call in (["search", "queen"], ["resolve", '{"id":"VMoOJTbePZM","title":"Mother Love","artist":"Queen","durationMs":289000}']):
    out = subprocess.run(["node", "web/test.mjs", *call], cwd=HERE, capture_output=True, timeout=120).stdout.decode("utf8")
    if not out.startswith('{"ok":true'):
        sys.exit(f"Проверка не прошла ({call[0]}), ничего не выпускаю: {out[:300]}")
build = int((HERE / "Resources/engine/build.txt").read_text())
sha = hashlib.sha256(engine.read_bytes()).hexdigest()
sign = """const c=require('crypto'),f=require('fs');process.stdout.write(c.sign(null,Buffer.from(process.argv[1]),f.readFileSync(process.argv[2])).toString('base64'))"""
signature = subprocess.run(["node", "-e", sign, f"mef-engine:{API}:{build}:{sha}", str(HERE / "keys/engine.pem")], capture_output=True, check=True).stdout.decode()

status, old = read(f"engine-{API}.json")
if status not in (200, 404):
    sys.exit(f"Хранилище ответило {status}, ничего не меняю")
was = json.loads(old) if status == 200 else None
if was and was["build"] >= build:
    sys.exit("На сервере уже эта или более новая сборка движка")
name = f"engine-{API}-{build}.js"
put(engine, name, "text/javascript; charset=utf-8", KEEP)
status, got = read(name)
if status != 200 or hashlib.sha256(got).hexdigest() != sha:
    sys.exit("Файл не открывается по публичной ссылке")
note = HERE / "build/engine.json"
note.parent.mkdir(exist_ok=True)
note.write_text(json.dumps({"build": build, "file": name, "sha256": sha, "signature": signature}), encoding="utf8")
put(note, f"engine-{API}.json", "application/json", "no-cache")
if was:
    delete(was["file"])
print("Движок", build, "выпущен")
