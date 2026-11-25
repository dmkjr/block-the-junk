"""Minimal App Store Connect API client using the SiteKings key in ~/private_keys/apple-signing.env."""
import os, sys, time, jwt, requests

APP_ID = "6838997393"  # Report the Junk
B = "https://api.appstoreconnect.apple.com"

env = {}
for line in open(os.path.expanduser("~/private_keys/apple-signing.env")):
    if "=" in line and not line.startswith("#"):
        k, v = line.strip().split("=", 1)
        env[k] = v.strip("\"'")
KID, ISS = env["MACOS_NOTARY_KEY_ID"], env["MACOS_NOTARY_ISSUER_ID"]
KEY = open(os.path.expanduser(env.get("MACOS_NOTARY_KEY_PATH") or f"~/private_keys/AuthKey_{KID}.p8")).read()


def call(method, path, body=None):
    t = jwt.encode({"iss": ISS, "iat": int(time.time()), "exp": int(time.time()) + 1100, "aud": "appstoreconnect-v1"},
                   KEY, algorithm="ES256", headers={"kid": KID})
    r = requests.request(method, B + path, json=body, headers={"Authorization": "Bearer " + t})
    if r.status_code >= 400:
        sys.exit(f"{method} {path} -> {r.status_code} {r.text[:800]}")
    return r.json() if r.text else {}


