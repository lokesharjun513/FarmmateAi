"""Read-only APK comparison. Run from mobile/ with one or more APK paths."""
import collections
import hashlib
import pathlib
import sys
import zipfile


def inspect_apk(path):
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    print(f"{path.name}: {path.stat().st_size:,} bytes sha256={digest}")
    sizes = collections.Counter()
    assets = {}
    with zipfile.ZipFile(path) as apk:
        for entry in apk.infolist():
            name = entry.filename
            if name.startswith("lib/"):
                group = name.split("/")[1]
            elif name.startswith("assets/flutter_assets/"):
                group = "flutter_assets"
                assets[name] = hashlib.sha256(apk.read(entry)).hexdigest()
            elif name.endswith(".dex"):
                group = "dex"
            else:
                group = "other"
            sizes[group] += entry.compress_size
        sizes["packaging"] = path.stat().st_size - sum(sizes.values())
        print("  ZIP bytes:", dict(sizes))
        print("  native:", {i.filename: i.compress_size for i in apk.infolist()
                             if i.filename.startswith("lib/arm64-v8a/")})
    media = {k: v for k, v in assets.items() if "/assets/weather/" in k or "/assets/crops/" in k}
    print("  media:", len(media), "duplicate Flutter entries:", len(assets) - len(set(assets.values())))
    return media


if __name__ == "__main__":
    baseline = None
    for arg in sys.argv[1:]:
        media = inspect_apk(pathlib.Path(arg))
        if baseline is None:
            baseline = media
        elif media != baseline:
            raise SystemExit(f"Weather/crop bundle mismatch: {arg}")
