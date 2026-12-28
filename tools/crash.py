"""Prints where the app crashed, from the newest crash reports on this Mac."""
import glob, json, os

reports = sorted(glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/Holdfast-*.ips")), key=os.path.getmtime)
for path in reports[-2:]:
    with open(path) as f:
        head, body = f.read().split("\n", 1)
    d = json.loads(body)
    images = d["usedImages"]
    print("CRASH", d.get("exception"), d.get("termination"), d.get("asi"))
    for frame in d["threads"][d["faultingThread"]]["frames"][:25]:
        print("CRASH ", images[frame["imageIndex"]].get("name"), frame.get("symbol"), frame.get("sourceFile", ""), frame.get("sourceLine", ""))
