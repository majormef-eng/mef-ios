"""The storage both publish scripts use. The keys come from ../android/.r2.env, like for the Android releases."""
import hashlib, re, subprocess, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
env = dict(re.findall(r"^\s*(\w+)\s*=\s*[\"']?(.*?)[\"']?\s*$", (HERE / "../android/.r2.env").read_text(encoding="utf8"), re.M))
FOLDER = "liner-updates/ios/mef"
STORE = f"https://{env['R2_ACCOUNT_ID']}.r2.cloudflarestorage.com/{env['R2_BUCKET']}/{FOLDER}"
PUBLIC = f"{env['R2_PUBLIC_URL'].rstrip('/')}/{FOLDER}"


def curl(*args):
    # the keys go through stdin, not the command line
    auth = f'user = "{env["R2_ACCESS_KEY_ID"]}:{env["R2_SECRET_ACCESS_KEY"]}"\naws-sigv4 = "aws:amz:auto:s3"\n'
    subprocess.run(["curl", "-fsS", "-m", "300", "-K", "-", *args], input=auth.encode(), check=True)


def put(path, name, kind, cache):
    sha = hashlib.sha256(path.read_bytes()).hexdigest()
    curl("-H", f"x-amz-content-sha256: {sha}", "-H", f"Content-Type: {kind}", "-H", f"Cache-Control: {cache}", "-T", str(path), f"{STORE}/{name}")


def delete(name):
    curl("-X", "DELETE", "-H", "x-amz-content-sha256: UNSIGNED-PAYLOAD", f"{STORE}/{name}")


def read(name):
    r = subprocess.run(["curl", "-sS", "-m", "120", "-w", "%{http_code}", f"{PUBLIC}/{name}?t={int(time.time())}"], capture_output=True, check=True).stdout
    return int(r[-3:]), r[:-3]


KEEP = "public, max-age=31536000, immutable"
