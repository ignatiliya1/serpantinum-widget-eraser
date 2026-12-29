#!/usr/bin/env python3
# What's in front on the wallpaper, as a mask the size of the screen.
#   cutout.py <wallpaper> <out.png> <kind> <screen width> <screen height> [fetch]
#   anime    = isnet-anime: drawn characters
#   photo    = isnet-general-use: anything that clearly stands out (people, a train, a car)
#   depth:N  = Depth Anything v2 small: everything nearer than N (0 = only the very front .. 100 = almost all);
#              depth alone picks N itself (where near and far split). For landscapes, where nothing stands out
#   auto     = anime, else photo, else depth
# With "fetch", missing models are downloaded to ~/.rembg (~170 MB each, depth ~100 MB). The wallpaper stays on the
# computer. All of them are checked: depth here, the other two by rembg.
# out.png = white with the mask as alpha. Prints {"used": kind, "level": N}. Exit 3 = rembg missing, 4 = nothing found,
# 5 = download failed, 6 = a model is missing and "fetch" was not given
import fcntl
import hashlib
import json
import os
import sys
import urllib.request

DEPTH_URL = "https://huggingface.co/onnx-community/depth-anything-v2-small/resolve/4472b7362082ad9968fee890ca0f1e5aca36b93d/onnx/model.onnx"
DEPTH_SHA256 = "afb6a5c28f3b6bf1618c6e43f02073ef9dfdc70e937502d51603e57b0a1df10c"
VERSION = 2
# rembg moves its models when XDG_DATA_HOME is set: keep them in one place
for name in ("REMBG_HOME", "U2NET_HOME"):
    os.environ.setdefault(name, os.path.expanduser("~/.rembg"))

FETCH = len(sys.argv) > 6 and sys.argv[6] == "fetch"


class Missing(Exception):
    pass


class DownloadFailed(Exception):
    pass


def fetch_depth(model):
    part, digest = model + ".part", hashlib.sha256()
    os.makedirs(os.path.dirname(model), exist_ok=True)
    try:
        with open(part, "ab") as f:
            fcntl.flock(f, fcntl.LOCK_EX)  # every screen runs its own copy of this: the second one waits
            if os.path.exists(model):
                return
            f.truncate(0)
            with urllib.request.urlopen(DEPTH_URL, timeout=30) as r:
                while chunk := r.read(1 << 20):
                    f.write(chunk)
                    digest.update(chunk)
            f.flush()
            if digest.hexdigest() != DEPTH_SHA256:
                f.truncate(0)
                raise ValueError("the depth model has the wrong checksum")
            os.replace(part, model)
    except Exception as e:
        raise DownloadFailed(e) from e


def depth_map(img, src, cache):
    """near = 1.0, float32 at the model's size (~1036 wide), cached per wall.png: the slider only re-cuts it"""
    import numpy as np
    key = os.path.join(cache, "depth-" + hashlib.md5(f"{os.path.abspath(src)}|{img.size}".encode()).hexdigest() + ".npy")
    if os.path.exists(key) and os.path.getmtime(key) >= os.path.getmtime(src):
        return np.load(key)
    from PIL import Image
    import onnxruntime as ort
    model = os.path.expanduser("~/.rembg/models/depth/model.onnx")
    if not os.path.exists(model):
        if not FETCH:
            raise Missing("depth")
        fetch_depth(model)
    sess = ort.InferenceSession(model, providers=["CPUExecutionProvider"])
    # sides multiples of 14 at about the wall's shape; bigger = finer edges, ~1.5 s on a laptop CPU
    w = 1036
    h = max(14, round(w * img.height / img.width / 14) * 14)
    x = np.asarray(img.resize((w, h), Image.BICUBIC), dtype=np.float32) / 255
    x = ((x - [0.485, 0.456, 0.406]) / [0.229, 0.224, 0.225]).transpose(2, 0, 1)[None].astype(np.float32)
    d = sess.run(None, {sess.get_inputs()[0].name: x})[0][0]
    d = ((d - d.min()) / (d.max() - d.min() + 1e-6)).astype(np.float32)
    os.makedirs(cache, exist_ok=True)
    np.save(key + ".tmp.npy", d)
    os.replace(key + ".tmp.npy", key)
    return d


def otsu(gray):
    hist = gray.histogram()
    total = sum(hist)
    sum_all = sum(i * h for i, h in enumerate(hist))
    best, best_t, w_b, sum_b = 0, 128, 0, 0
    for t in range(256):
        w_b += hist[t]
        if not w_b or w_b == total:
            continue
        sum_b += t * hist[t]
        m_b = sum_b / w_b
        m_f = (sum_all - sum_b) / (total - w_b)
        between = w_b * (total - w_b) * (m_b - m_f) ** 2
        if between > best:
            best, best_t = between, t
    return best_t


def by_depth(img, src, level, cache):
    import numpy as np
    from PIL import Image, ImageFilter
    d = depth_map(img, src, cache)
    if level is None:
        level = round(100 - otsu(Image.fromarray((d * 255).astype(np.uint8))) * 100 / 255)
    # level 0 = only the very front .. 100 = nearly everything
    t = 1 - level / 100
    # cut at the model's size from the float depth (no 8-bit steps), a soft ramp a few depth units wide
    lo = np.clip((d - t) / 0.03 + 0.5, 0, 1)
    m = Image.fromarray((lo * 255).astype(np.uint8)).resize(img.size, Image.LANCZOS)
    # round the outline: blur, then pull it back to a crisp but antialiased edge
    m = m.filter(ImageFilter.GaussianBlur(3))
    m = m.point(lambda v: max(0, min(255, (v - 128) * 3 + 128)))
    return m, level


def by_model(img, model):
    from rembg import new_session, remove
    home = os.path.expanduser(os.environ["U2NET_HOME"])
    here = any(os.path.exists(os.path.join(home, d, model + ".onnx")) for d in ("", "models/" + model))
    if not here and not FETCH:
        raise Missing(model)
    try:
        session = new_session(model)
    except Exception as e:
        if here:
            raise
        raise DownloadFailed(e) from e
    mask = remove(img, session=session, only_mask=True).convert("L")
    hist = mask.histogram()
    # a model that's sure marks its subject near-white; a grey haze is a guess that would only fade the clock
    if sum(hist[220:]) / sum(hist) < 0.01:
        return None
    return mask.point(lambda v: max(0, min(255, (v - 90) * 255 // 70)))


def with_ink(mask, img, reach=8):
    """drawn characters: the model often stops in the middle of the black outline, which leaves it dashed on top of a
    bright clock. Take in the dark line pixels right next to the mask, a few steps outwards"""
    import numpy as np
    from PIL import Image, ImageFilter
    m = np.asarray(mask, dtype=np.float32) / 255
    lum = np.asarray(img.convert("L"), dtype=np.float32)
    # a line is darker than what's on both sides of it (closing minus the picture); a dark background is not
    closed = np.asarray(img.convert("L").filter(ImageFilter.MaxFilter(11)).filter(ImageFilter.MinFilter(11)), dtype=np.float32)
    ink = np.clip((80 - lum) / 52, 0, 1) * np.clip((closed - lum - 14) / 16, 0, 1)
    for _ in range(reach):
        p = np.pad(m, 1, mode="edge")
        near = np.max([p[1:-1, 1:-1], p[:-2, 1:-1], p[2:, 1:-1], p[1:-1, :-2], p[1:-1, 2:]], axis=0)
        m = np.maximum(m, np.where(near > 0.2, ink, 0))
    return Image.fromarray((m * 255).astype(np.uint8))


def main():
    src, out = sys.argv[1], sys.argv[2]
    kind, size = sys.argv[3], (int(sys.argv[4]), int(sys.argv[5]))
    cache = os.path.dirname(os.path.abspath(out))
    meta = out + ".json"
    if os.path.exists(out) and os.path.exists(meta) and os.path.getmtime(out) >= os.path.getmtime(src):
        info = json.load(open(meta))
        if info.get("v") == VERSION:
            print(json.dumps(info))
            return 0 if info.get("used") else 4
    try:
        from PIL import Image, ImageOps
        import rembg  # noqa: F401
    except ImportError:
        print("rembg missing: run setup.sh", file=sys.stderr)
        return 3
    try:
        os.nice(10)
    except OSError:
        pass
    # filled and centred like the shell shows it
    img = ImageOps.fit(Image.open(src).convert("RGB"), size, Image.LANCZOS)
    mask, used, level = None, "", None
    if kind.startswith("depth"):
        n = kind.split(":", 1)[1] if ":" in kind else ""
        mask, level = by_depth(img, src, max(0, min(100, int(n))) if n.isdigit() else None, cache)
        used = "depth"
    else:
        for k, model in (("anime", "isnet-anime"), ("photo", "isnet-general-use")):
            if kind in (k, "auto"):
                mask = by_model(img, model)
                if mask is not None:
                    used = k
                    if k == "anime":
                        mask = with_ink(mask, img)
                    break
        if mask is None and kind == "auto":
            mask, level = by_depth(img, src, None, cache)
            used = "depth"
    if mask is None:
        mask = Image.new("L", img.size, 0)
    res = Image.new("RGBA", img.size, (255, 255, 255, 0))
    res.putalpha(mask)
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    res.save(out + ".tmp.png")
    os.replace(out + ".tmp.png", out)
    info = {"used": used, "level": level, "v": VERSION}
    with open(meta, "w") as f:
        json.dump(info, f)
    print(json.dumps(info))
    return 0 if used else 4


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Missing as e:
        print(f"model missing: {e}", file=sys.stderr)
        sys.exit(6)
    except DownloadFailed as e:
        print(f"download failed: {e}", file=sys.stderr)
        sys.exit(5)
