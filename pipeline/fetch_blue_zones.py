"""Blue zones: SF's disabled parking spaces on the street, for the parking layer on the map.

Usage: uv run fetch_blue_zones.py
Dataset: Blue Curb Spaces, https://data.sf.gov/d/g69s-9jxr (SFMTA's sign inventory, one row per sign)
Writes web/public/data/parking-sf.json and copies it into the iOS app.

Cleaning:
  - only blue zone signs (R99C) that are still up (not retired or deleted)
  - thousands of rows share a few placeholder points (one by Diamond St, one out at Hunters Point):
    any point with more than MAX_SIGNS signs on it is dropped
  - two signs within MERGE_M on the same block are one space
"""
import json
import math
import re
from collections import Counter
from pathlib import Path

import requests

URL = "https://data.sf.gov/resource/g69s-9jxr.json"   # data.sfgov.org now only redirects here
ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = Path(__file__).parent / "data"
OUT = ROOT / "web" / "public" / "data" / "parking-sf.json"
MAX_SIGNS = 5
MERGE_M = 10
KX, KY = 111320 * math.cos(math.radians(37.77)), 110540


def street(s: str | None) -> str:
    """'JEFFERSON ST \\ RICHARD HENRY DANA PL' -> 'Jefferson St', '03RD ST' -> '3rd St'."""
    if not s:
        return ""
    s = re.split(r"\s*\\\s*", s.strip())[0]
    words = [re.sub(r"^0+(\d)", r"\1", w).capitalize() if not w[0].isdigit() else re.sub(r"^0+(\d)", r"\1", w).lower()
             for w in s.split()]
    return " ".join(re.sub(r"^(Mc|O')([a-z])", lambda m: m.group(1) + m.group(2).upper(), w) for w in words)


def parse(row: dict) -> dict | None:
    lon, lat = row["shape"]["coordinates"]
    rng = row.get("street_address_range") or ""
    m = re.match(r"\s*(\d+)\s*-\s*\d+\s+(.*)", rng)
    side = (row.get("corner_side_facing") or "").strip().lower()
    legend = row.get("legend") or ""
    return {
        "lon": round(lon, 6), "lat": round(lat, 6),
        "street": street(m.group(2) if m else rng),
        "block": int(m.group(1)) if m else None,
        "side": side.replace(" side", "") if side.endswith(" side") else None,
        "from": street(row.get("from_st")), "to": street(row.get("to_st")),
        "van": "VAN" in legend or row.get("sign_code", "").endswith(".0002"),
        "cnn": row.get("cnn"),
    }


def main():
    resp = requests.get(URL, params={"$limit": 50_000}, timeout=120)
    resp.raise_for_status()
    rows = resp.json()
    DATA_DIR.mkdir(exist_ok=True)
    (DATA_DIR / "blue_zones.json").write_text(json.dumps(rows))
    print(f"  {len(rows)} signs")

    live = [r for r in rows if r.get("shape") and r.get("status_code") not in ("RETD", "D")
            and (r.get("sign_code") or "").startswith("R99C")]
    key = lambda r: tuple(round(c, 5) for c in r["shape"]["coordinates"])
    piles = Counter(key(r) for r in live)
    live = [r for r in live if piles[key(r)] <= MAX_SIGNS]
    print(f"  {len(live)} live blue zone signs after dropping placeholder points")

    spots: list[dict] = []
    for r in live:
        s = parse(r)
        near = next((o for o in spots if o["cnn"] == s["cnn"]
                     and math.hypot((o["lon"] - s["lon"]) * KX, (o["lat"] - s["lat"]) * KY) < MERGE_M), None)
        if near:
            near["van"] = near["van"] or s["van"]
        else:
            spots.append(s)
    for s in spots:
        del s["cnn"]

    as_of = max((r.get("data_as_of") or "" for r in rows), default="")[:10]
    out = {"source": "SFMTA Blue Curb Spaces (DataSF g69s-9jxr)", "asOf": as_of, "spots": spots}
    OUT.write_text(json.dumps(out, separators=(",", ":")))
    print(f"Saved {OUT.relative_to(ROOT)}: {len(spots)} spaces, {sum(s['van'] for s in spots)} van accessible")
    ios = ROOT / "ios" / "Even" / "Even" / "Data"
    if ios.is_dir():
        (ios / OUT.name).write_bytes(OUT.read_bytes())
        print(f"Copied to {(ios / OUT.name).relative_to(ROOT)}")


if __name__ == "__main__":
    main()
