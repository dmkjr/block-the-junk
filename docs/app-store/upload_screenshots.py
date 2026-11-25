"""Replace Report the Junk App Store screenshots with docs/app-store/screenshots/<device>/*.png. Draft only, never submits."""
import glob, hashlib, os, time, requests
from asc_api import call, APP_ID

HERE = os.path.dirname(os.path.abspath(__file__))
SETS = {"iphone-6.9": "APP_IPHONE_67", "ipad-13": "APP_IPAD_PRO_3GEN_129"}

ver = call("GET", f"/v1/apps/{APP_ID}/appStoreVersions?filter[platform]=IOS&filter[appStoreState]=PREPARE_FOR_SUBMISSION")["data"][0]
loc = [l for l in call("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations")["data"] if l["attributes"]["locale"] == "en-US"][0]
existing = {s["attributes"]["screenshotDisplayType"]: s["id"] for s in call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]}

for folder, display in SETS.items():
    files = sorted(glob.glob(os.path.join(HERE, "screenshots", folder, "*.png")))
    if not files:
        print("no screenshots for", folder); continue
    set_id = existing.get(display) or call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
        "attributes": {"screenshotDisplayType": display},
        "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}})["data"]["id"]
    for old in call("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots")["data"]:
        call("DELETE", f"/v1/appScreenshots/{old['id']}")
    for path in files:
        data = open(path, "rb").read()
        shot = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
            "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})["data"]
        for op in shot["attributes"]["uploadOperations"]:
            chunk = data[op["offset"]:op["offset"] + op["length"]]
            r = requests.request(op["method"], op["url"], data=chunk, headers={h["name"]: h["value"] for h in op["requestHeaders"]})
            r.raise_for_status()
        call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
        print(folder, os.path.basename(path), "uploaded")
    for _ in range(20):
        states = [s["attributes"]["assetDeliveryState"]["state"] for s in call("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots")["data"]]
        if all(s in ("COMPLETE", "FAILED") for s in states):
            break
        time.sleep(3)
    print(folder, "states:", states)
