#!/usr/bin/env python3
"""Fills in Swapecito's App Store listing through the App Store Connect API, from appstore/metadata.json.

Run by .github/workflows/appstore.yml with the same API key the TestFlight workflow uses (ASC_KEY_ID, ASC_ISSUER_ID,
ASC_PRIVATE_KEY). Safe to run again: it updates what exists and only creates what's missing. It sets the app's
categories, content rights, age rating, free price and availability, the name, subtitle and privacy URL per language,
version 1.0's texts, URLs, copyright and screenshots, the review contact and notes, and the build.
With SUBMIT=true it also submits version 1.0 for review.

Apple's API can't fill in App Privacy (the data questionnaire), and this script doesn't send the demo account's
password or a contact phone: those are entered once in App Store Connect.
"""
import hashlib, json, os, re, sys, time, urllib.error, urllib.parse, urllib.request
from pathlib import Path

import jwt  # PyJWT

API = "https://api.appstoreconnect.apple.com"
ROOT = Path(__file__).resolve().parent.parent
META = json.loads((ROOT / "appstore/metadata.json").read_text())
SUBMIT = os.environ.get("SUBMIT", "false").lower() == "true"
WANT_BUILD = os.environ.get("BUILD", "").strip()
RESUBMIT = os.environ.get("RESUBMIT", "false").lower() == "true"

_tok = {"t": None, "exp": 0}


def token():
    if time.time() > _tok["exp"] - 60:
        exp = int(time.time()) + 15 * 60
        _tok["t"] = jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "exp": exp, "aud": "appstoreconnect-v1"},
                               os.environ["ASC_PRIVATE_KEY"], algorithm="ES256",
                               headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})
        _tok["exp"] = exp
    return _tok["t"]


class ApiError(Exception):
    pass


def call(method, path, body=None, params=None, ok=(200, 201, 204)):
    url = path if path.startswith("http") else API + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        raw = e.read().decode(errors="replace")
        if e.code in ok:
            return json.loads(raw) if raw else {}
        try:
            errs = []
            for x in json.loads(raw).get("errors", []):
                errs.append(f"{x.get('code')}: {x.get('title')} — {x.get('detail')}")
                for where, lst in (x.get("meta", {}).get("associatedErrors") or {}).items():
                    for y in lst:
                        errs.append(f"    {where.rsplit('/', 1)[-1]}: {y.get('code')} — {y.get('detail') or y.get('title')}")
        except Exception:
            errs = [raw[:500]]
        raise ApiError(f"{method} {path} → {e.code}\n  " + "\n  ".join(errs))


def get(path, **params):
    return call("GET", path, params=params or None)


def rel(type_, id_):
    return {"data": {"type": type_, "id": id_}}


def step(name):
    print(f"\n== {name}", flush=True)


problems = []


def soft(name, fn):
    """Run one part; on an API error, report it and carry on with the rest."""
    step(name)
    try:
        fn()
    except ApiError as e:
        print("  ! " + str(e))
        problems.append(name)


# ---------- the app ----------
step("App")
apps = get("/v1/apps", **{"filter[bundleId]": META["bundleId"]})["data"]
if not apps:
    sys.exit(f"No app with bundle ID {META['bundleId']} in App Store Connect")
app = apps[0]
APP = app["id"]
print(f"  {app['attributes']['name']} ({APP}), primary language {app['attributes'].get('primaryLocale')}")


def content_rights():
    call("PATCH", f"/v1/apps/{APP}", {"data": {"type": "apps", "id": APP,
         "attributes": {"contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"}}})
    print("  does not use third-party content")


soft("Content rights", content_rights)

# ---------- app info: categories, names, age rating ----------
infos = get(f"/v1/apps/{APP}/appInfos")["data"]
live_states = {"READY_FOR_DISTRIBUTION", "READY_FOR_SALE", "REPLACED_WITH_NEW_INFO"}
info = next((i for i in infos if (i["attributes"].get("state") or i["attributes"].get("appStoreState")) not in live_states), infos[0])
INFO = info["id"]


def categories():
    call("PATCH", f"/v1/appInfos/{INFO}", {"data": {"type": "appInfos", "id": INFO, "relationships": {
        "primaryCategory": rel("appCategories", META["primaryCategory"]),
        "secondaryCategory": rel("appCategories", META["secondaryCategory"])}}})
    print(f"  {META['primaryCategory']} / {META['secondaryCategory']}")


def info_localizations():
    have = {l["attributes"]["locale"]: l["id"] for l in get(f"/v1/appInfos/{INFO}/appInfoLocalizations")["data"]}
    for loc, t in META["localizations"].items():
        attrs = {"name": t["name"], "subtitle": t["subtitle"], "privacyPolicyUrl": META["privacyPolicyUrl"]}
        if loc in have:
            call("PATCH", f"/v1/appInfoLocalizations/{have[loc]}",
                 {"data": {"type": "appInfoLocalizations", "id": have[loc], "attributes": attrs}})
        else:
            call("POST", "/v1/appInfoLocalizations", {"data": {"type": "appInfoLocalizations",
                 "attributes": {"locale": loc, **attrs}, "relationships": {"appInfo": rel("appInfos", INFO)}}})
        print(f"  {loc}: {t['name']} — {t['subtitle']}")


def age_rating():
    decl = get(f"/v1/appInfos/{INFO}/ageRatingDeclaration")["data"]
    cur = decl["attributes"]
    # only the questions this API version has; members chat with each other in their rooms
    yes = {"messagingAndChat", "userGeneratedContent"}
    attrs = {}
    for k, v in cur.items():
        if "Override" in k or k.startswith(("grac", "korea")):
            continue  # country-specific ratings set by hand, if ever
        if v is not None:
            continue  # already answered (here or in App Store Connect): leave it
        if k in yes:
            attrs[k] = True
        elif isinstance(v, bool) or k in ("unrestrictedWebAccess", "gambling", "lootBox", "advertising", "ageAssurance",
                                          "parentalControls", "healthOrWellnessTopics", "seventeenPlus"):
            attrs[k] = False
        elif isinstance(v, str) or v is None:
            if k in ("kidsAgeBand", "ageRatingOverride", "koreaAgeRatingOverride", "ageRatingOverrideV2",
                     "developerAgeRatingInfoUrl"):
                continue
            attrs[k] = "NONE"
    if not attrs:
        print("  all questions already answered (left as they are)")
        return
    for _ in range(3):  # a question we guessed as text but Apple wants as yes/no: retry it as "no"
        try:
            call("PATCH", f"/v1/ageRatingDeclarations/{decl['id']}",
                 {"data": {"type": "ageRatingDeclarations", "id": decl["id"], "attributes": attrs}})
            break
        except ApiError as e:
            wrong = re.findall(r"attribute '(\w+)'. Expected a BOOLEAN", str(e))
            if not wrong:
                raise
            for k in wrong:
                attrs[k] = k in yes
    print("  no violence, sexual content, drugs, gambling or horror; messaging and user content: yes")


soft("Categories", categories)
soft("Name, subtitle and privacy policy per language", info_localizations)
soft("Age rating", age_rating)


# ---------- price and availability ----------
def price():
    sched = call("GET", f"/v1/apps/{APP}/appPriceSchedule", ok=(200, 404))
    if sched.get("data"):
        base = call("GET", f"/v1/appPriceSchedules/{sched['data']['id']}/manualPrices", ok=(200, 404))
        if base.get("data"):
            print("  a price is already set (left as it is)")
            return
    pts = get(f"/v1/apps/{APP}/appPricePoints", **{"filter[territory]": "USA", "limit": "200"})["data"]
    free = next(p for p in pts if float(p["attributes"]["customerPrice"]) == 0)
    call("POST", "/v1/appPriceSchedules", {
        "data": {"type": "appPriceSchedules", "relationships": {
            "app": rel("apps", APP), "baseTerritory": rel("territories", "USA"),
            "manualPrices": {"data": [{"type": "appPrices", "id": "${free}"}]}}},
        "included": [{"type": "appPrices", "id": "${free}", "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": rel("appPricePoints", free["id"])}}]})
    print("  free")


def availability():
    # everywhere except China mainland, which needs a security assessment and an AIGC filing first
    skip = {"CHN"}
    have = call("GET", f"/v1/apps/{APP}/appAvailabilityV2", ok=(200, 404))
    if have.get("data"):
        ta, url = [], f"{API}/v2/appAvailabilities/{have['data']['id']}/territoryAvailabilities?limit=200&include=territory"
        while url:
            page = call("GET", url)
            ta += page["data"]
            url = page.get("links", {}).get("next")
        off = 0
        for t in ta:
            tid = t["relationships"]["territory"]["data"]["id"]
            if tid in skip and t["attributes"].get("available"):
                call("PATCH", f"/v1/territoryAvailabilities/{t['id']}",
                     {"data": {"type": "territoryAvailabilities", "id": t["id"], "attributes": {"available": False}}})
                off += 1
        print(f"  already set; {'took China mainland out' if off else 'China mainland is out'}")
        return
    terr, url = [], f"{API}/v1/territories?limit=200"
    while url:
        page = call("GET", url)
        terr += [t["id"] for t in page["data"]]
        url = page.get("links", {}).get("next")
    call("POST", "/v2/appAvailabilities", {
        "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": False},
                 "relationships": {"app": rel("apps", APP), "territoryAvailabilities": {
                     "data": [{"type": "territoryAvailabilities", "id": "${" + t + "}"} for t in terr]}}},
        "included": [{"type": "territoryAvailabilities", "id": "${" + t + "}", "attributes": {"available": t not in skip},
                      "relationships": {"territory": rel("territories", t)}} for t in terr]})
    print(f"  {len(terr) - len(skip)} countries and regions (not China mainland)")


soft("Price", price)
soft("Availability", availability)

# ---------- pull a version out of review to swap its build ----------
if RESUBMIT:
    step("Take the version out of review")
    if not WANT_BUILD:
        sys.exit("RESUBMIT needs BUILD: the build that replaces the one in review")
    ready = get("/v1/builds", **{"filter[app]": APP, "filter[processingState]": "VALID",
                                 "filter[version]": WANT_BUILD})["data"]
    if not ready:
        sys.exit(f"Build {WANT_BUILD} isn't processed yet: nothing was taken out of review. Try again in a few minutes.")
    subs = get("/v1/reviewSubmissions", **{"filter[app]": APP, "filter[platform]": "IOS"})["data"]
    for sb in subs:
        if sb["attributes"].get("state") in ("WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES"):
            call("PATCH", f"/v1/reviewSubmissions/{sb['id']}", {"data": {"type": "reviewSubmissions", "id": sb["id"],
                 "attributes": {"canceled": True}}})
            print(f"  cancelled review submission {sb['id'][:8]} ({sb['attributes'].get('state')})")
    for _ in range(40):  # Apple takes a moment to hand the version back
        vs = get(f"/v1/apps/{APP}/appStoreVersions", **{"filter[platform]": "IOS"})["data"]
        states = [(v["attributes"].get("appVersionState") or v["attributes"].get("appStoreState")) for v in vs]
        if any(x in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "READY_FOR_REVIEW") for x in states):
            print(f"  version back to {states}")
            break
        time.sleep(10)

# ---------- version 1.0 ----------
step("Version")
vers = get(f"/v1/apps/{APP}/appStoreVersions", **{"filter[platform]": "IOS"})["data"]
editable = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "READY_FOR_REVIEW", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
ver = next((v for v in vers if (v["attributes"].get("appVersionState") or v["attributes"].get("appStoreState")) in editable
            or v["attributes"].get("appStoreState") in editable), None)
if not ver:
    for v in vers:
        a = v["attributes"]
        print(f"  version {a['versionString']}: {a.get('appVersionState') or a.get('appStoreState')}")
    for sb in get("/v1/reviewSubmissions", **{"filter[app]": APP, "filter[platform]": "IOS"})["data"]:
        print(f"  review submission {sb['id'][:8]}: {sb['attributes'].get('state')} "
              f"(submitted {sb['attributes'].get('submittedDate')})")
    if vers:
        print("\nNo version can be edited now (it is in review or live): nothing changed.")
        sys.exit(0)
    ver = call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions",
               "attributes": {"platform": "IOS", "versionString": META["version"]},
               "relationships": {"app": rel("apps", APP)}}})["data"]
VER = ver["id"]
print(f"  {ver['attributes']['versionString']} ({ver['attributes'].get('appVersionState') or ver['attributes'].get('appStoreState')})")
call("PATCH", f"/v1/appStoreVersions/{VER}", {"data": {"type": "appStoreVersions", "id": VER, "attributes": {
    "copyright": META["copyright"], "releaseType": "MANUAL"}}})
print(f"  © {META['copyright']}; released by hand after approval")


def version_localizations():
    have = {l["attributes"]["locale"]: l["id"] for l in get(f"/v1/appStoreVersions/{VER}/appStoreVersionLocalizations")["data"]}
    for loc, t in META["localizations"].items():
        attrs = {"description": t["description"], "keywords": t["keywords"], "promotionalText": t["promotionalText"],
                 "supportUrl": META["supportUrl"], "marketingUrl": META["marketingUrl"]}
        if loc in have:
            call("PATCH", f"/v1/appStoreVersionLocalizations/{have[loc]}",
                 {"data": {"type": "appStoreVersionLocalizations", "id": have[loc], "attributes": attrs}})
        else:
            have[loc] = call("POST", "/v1/appStoreVersionLocalizations", {"data": {"type": "appStoreVersionLocalizations",
                             "attributes": {"locale": loc, **attrs},
                             "relationships": {"appStoreVersion": rel("appStoreVersions", VER)}}})["data"]["id"]
        print(f"  {loc}: description, keywords, promotional text, support and marketing URLs")
    return have


def screenshots(locs):
    for loc, folder in META["screenshots"].items():
        files = sorted((ROOT / folder).glob("*.png"))
        sets = get(f"/v1/appStoreVersionLocalizations/{locs[loc]}/appScreenshotSets")["data"]
        sset = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == "APP_IPHONE_67"), None)
        if not sset:
            sset = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                        "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
                        "relationships": {"appStoreVersionLocalization": rel("appStoreVersionLocalizations", locs[loc])}}})["data"]
        olds = get(f"/v1/appScreenshotSets/{sset['id']}/appScreenshots")["data"]
        if [o["attributes"].get("sourceFileChecksum") for o in olds] == [hashlib.md5(f.read_bytes()).hexdigest() for f in files]:
            print(f"  {loc}: {len(files)} screenshots, unchanged")
            continue
        for old in olds:
            call("DELETE", f"/v1/appScreenshots/{old['id']}")
        for f in files:
            blob = f.read_bytes()
            shot = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
                        "attributes": {"fileName": f.name, "fileSize": len(blob)},
                        "relationships": {"appScreenshotSet": rel("appScreenshotSets", sset["id"])}}})["data"]
            for op in shot["attributes"]["uploadOperations"]:
                part = blob[op["offset"]:op["offset"] + op["length"]]
                req = urllib.request.Request(op["url"], data=part, method=op["method"],
                                             headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])})
                urllib.request.urlopen(req, timeout=120).read()
            call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
                 "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(blob).hexdigest()}}})
        print(f"  {loc}: {len(files)} screenshots (6.9\")")


def review_detail():
    d = META["review"]
    attrs = {k: d[k] for k in ("contactFirstName", "contactLastName", "contactEmail", "demoAccountName",
                               "demoAccountRequired", "notes")}
    # kept out of this public repo: repository secrets ASC_CONTACT_PHONE and ASC_DEMO_PASSWORD, when they are set
    if os.environ.get("CONTACT_PHONE"):
        attrs["contactPhone"] = os.environ["CONTACT_PHONE"].strip()
    if os.environ.get("DEMO_PASSWORD"):
        attrs["demoAccountPassword"] = os.environ["DEMO_PASSWORD"].strip()
    cur = call("GET", f"/v1/appStoreVersions/{VER}/appStoreReviewDetail", ok=(200, 404))
    if cur.get("data"):
        call("PATCH", f"/v1/appStoreReviewDetails/{cur['data']['id']}",
             {"data": {"type": "appStoreReviewDetails", "id": cur["data"]["id"], "attributes": attrs}})
        a = cur["data"]["attributes"]
        missing = [n for n, k in (("phone", "contactPhone"), ("demo password", "demoAccountPassword"))
                   if not a.get(k) and k not in attrs]
    else:
        if "contactPhone" not in attrs:
            raise ApiError("Apple needs a contact phone to create the review information: add the repository secret "
                           "ASC_CONTACT_PHONE (+351 …) and ASC_DEMO_PASSWORD, then run again")
        call("POST", "/v1/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": attrs,
             "relationships": {"appStoreVersion": rel("appStoreVersions", VER)}}})
        missing = [] if "demoAccountPassword" in attrs else ["demo password"]
    print(f"  contact {d['contactFirstName']} {d['contactLastName']}, demo account {d['demoAccountName']}, notes")
    if missing:
        print("  still to fill in App Store Connect: " + ", ".join(missing))


def build():
    params = {"filter[app]": APP, "filter[processingState]": "VALID", "sort": "-uploadedDate", "limit": "20",
              "filter[preReleaseVersion.version]": META["version"]}
    blds = get("/v1/builds", **params)["data"]
    pick = next((b for b in blds if not WANT_BUILD or b["attributes"]["version"] == WANT_BUILD), None)
    if not pick:
        raise ApiError(f"no processed build {WANT_BUILD or ''} yet (Apple may still be processing it)")
    call("PATCH", f"/v1/appStoreVersions/{VER}/relationships/build", {"data": {"type": "builds", "id": pick["id"]}})
    print(f"  build {pick['attributes']['version']}")


locs = {}


def _vl():
    locs.update(version_localizations())


soft("Texts per language", _vl)
if locs:
    soft("Screenshots", lambda: screenshots(locs))
soft("Review information", review_detail)
soft("Build", build)

# ---------- submit ----------
if SUBMIT:
    def shots_ready():
        for _ in range(40):
            busy = 0
            for l in get(f"/v1/appStoreVersions/{VER}/appStoreVersionLocalizations")["data"]:
                for st in get(f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets")["data"]:
                    for sh in get(f"/v1/appScreenshotSets/{st['id']}/appScreenshots")["data"]:
                        state = (sh["attributes"].get("assetDeliveryState") or {}).get("state")
                        if state != "COMPLETE":
                            busy += 1
            if not busy:
                return
            print(f"  {busy} screenshots still processing…", flush=True)
            time.sleep(15)

    def submit():
        shots_ready()
        # reuse a draft submission left by an earlier run
        drafts = get("/v1/reviewSubmissions", **{"filter[app]": APP, "filter[platform]": "IOS",
                                                  "filter[state]": "READY_FOR_REVIEW"})["data"]
        sub = drafts[0] if drafts else call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions",
                   "attributes": {"platform": "IOS"}, "relationships": {"app": rel("apps", APP)}}})["data"]
        items = get(f"/v1/reviewSubmissions/{sub['id']}/items")["data"]
        if not items:
            call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
                "reviewSubmission": rel("reviewSubmissions", sub["id"]), "appStoreVersion": rel("appStoreVersions", VER)}}})
        call("PATCH", f"/v1/reviewSubmissions/{sub['id']}", {"data": {"type": "reviewSubmissions", "id": sub["id"],
             "attributes": {"submitted": True}}})
        print("  submitted for review")
    soft("Submit for review", submit)

print("\nDone." + (f" Parts that failed: {', '.join(problems)}" if problems else " Everything was set."))
sys.exit(1 if problems else 0)
