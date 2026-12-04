#!/usr/bin/env python3
"""
Daily automated Nilesat 7.0W transponder feed generator.
Pulls the latest OpenPLi satellites.xml and builds a compact JSON feed
for the Flutter Sat Master Editor app (zero server cost via GitHub Pages).
"""
import datetime
import json
import os
import urllib.request
import xml.etree.ElementTree as ET

SAT_XML_URL = "https://raw.githubusercontent.com/OpenPLi/tuxbox-xml/master/xml/satellites.xml"
OUT_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "data", "nilesat_latest.json")

POL_MAP = {"0": "H", "1": "V"}
FEC_MAP = {
    "0": "auto", "1": "1/2", "2": "2/3", "3": "3/4",
    "4": "5/6", "5": "7/8", "6": "8/9", "7": "3/5",
    "8": "4/5", "9": "9/10",
}

def main():
    req = urllib.request.Request(SAT_XML_URL, headers={"User-Agent": "SatMasterFeedBot/1.0"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        xml_bytes = resp.read()

    root = ET.fromstring(xml_bytes)
    transponders = []
    sat_name = "Nilesat 7.0W"

    for sat in root.findall("sat"):
        pos = sat.attrib.get("position", "")
        # Nilesat 201 / 301 & Eutelsat 7 West A sit at -70 / -73 (7.0W / 7.3W)
        if pos in ("-70", "-73"):
            sat_name = sat.attrib.get("name", sat_name)
            for tp in sat.findall("transponder"):
                freq_khz = int(tp.attrib["frequency"])
                sr_hz = int(tp.attrib["symbol_rate"])
                transponders.append({
                    "freq": round(freq_khz / 1000),
                    "sr": round(sr_hz / 1000),
                    "pol": POL_MAP.get(tp.attrib.get("polarization", "0"), "H"),
                    "fec": FEC_MAP.get(tp.attrib.get("fec_inner", "0"), "auto"),
                })

    # Deduplicate by (freq, pol, sr)
    seen = set()
    unique_tps = []
    for t in sorted(transponders, key=lambda x: (x["freq"], x["pol"])):
        k = (t["freq"], t["pol"], t["sr"])
        if k not in seen:
            seen.add(k)
            unique_tps.append(t)

    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    payload = {
        "version": 1,
        "satellite": sat_name,
        "updated_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "transponder_count": len(unique_tps),
        "transponders": unique_tps,
        "channels": [],
    }
    with open(OUT_PATH, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)

    print(f"Generated {OUT_PATH} with {len(unique_tps)} transponders.")

if __name__ == "__main__":
    main()
