"""Push docs/app-store/metadata.md text fields to App Store Connect (draft only, never submits).

Usage: python push_metadata.py   (needs pyjwt, cryptography, requests and ~/private_keys/apple-signing.env)
"""
import os, re, sys
from asc_api import call, APP_ID

REVIEW_CONTACT_FROM_APP = "6802898282"  # SK RMM: reuse the company review contact
HERE = os.path.dirname(os.path.abspath(__file__))

md = open(os.path.join(HERE, "metadata.md")).read()


def section(name):
    m = re.search(r"^## " + re.escape(name) + r"[^\n]*\n(.*?)(?=^## |\Z)", md, re.S | re.M)
    return m.group(1).strip()


def field(label):
    return re.search(r"^- " + re.escape(label) + r"(?: \(\d+\))?: (.+)$", md, re.M).group(1).strip()


desc, promo, kw = section("Description"), section("Promotional text"), section("Keywords")
notes = section("App Review notes")
subtitle = field("Subtitle")
assert len(promo) <= 170 and len(kw) <= 100 and len(subtitle) <= 30 and len(desc) <= 4000, (len(promo), len(kw), len(subtitle))

ver = call("GET", f"/v1/apps/{APP_ID}/appStoreVersions?filter[platform]=IOS&filter[appStoreState]=PREPARE_FOR_SUBMISSION")["data"][0]
call("PATCH", f"/v1/appStoreVersions/{ver['id']}", {"data": {"type": "appStoreVersions", "id": ver["id"],
     "attributes": {"copyright": field("Copyright")}}})
loc = [l for l in call("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations")["data"] if l["attributes"]["locale"] == "en-US"][0]
call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}", {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"],
     "attributes": {"description": desc, "promotionalText": promo, "keywords": kw,
                    "supportUrl": field("Support URL"), "marketingUrl": field("Marketing URL")}}})

info = [i for i in call("GET", f"/v1/apps/{APP_ID}/appInfos")["data"] if i["attributes"].get("appStoreState") != "READY_FOR_SALE"][0]
iloc = [l for l in call("GET", f"/v1/appInfos/{info['id']}/appInfoLocalizations")["data"] if l["attributes"]["locale"] == "en-US"][0]
call("PATCH", f"/v1/appInfoLocalizations/{iloc['id']}", {"data": {"type": "appInfoLocalizations", "id": iloc["id"],
     "attributes": {"subtitle": subtitle, "privacyPolicyUrl": field("Privacy Policy URL")}}})

call("PATCH", f"/v1/apps/{APP_ID}", {"data": {"type": "apps", "id": APP_ID,
     "attributes": {"contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"}}})

# Review contact: copy from another SiteKings app; never printed.
src = None
for v in call("GET", f"/v1/apps/{REVIEW_CONTACT_FROM_APP}/appStoreVersions?filter[platform]=IOS&limit=5")["data"]:
    d = call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail").get("data")
    if d:
        src = d["attributes"]; break
attrs = {k: src[k] for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")} if src else {}
attrs.update({"demoAccountRequired": False, "notes": notes})
cur = call("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreReviewDetail").get("data")
if cur:
    call("PATCH", f"/v1/appStoreReviewDetails/{cur['id']}", {"data": {"type": "appStoreReviewDetails", "id": cur["id"], "attributes": attrs}})
else:
    call("POST", "/v1/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": attrs,
         "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver["id"]}}}}})
print("metadata pushed: description %d chars, keywords %d, promo %d, subtitle %d" % (len(desc), len(kw), len(promo), len(subtitle)))
