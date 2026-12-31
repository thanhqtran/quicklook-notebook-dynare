"""Rewrite katex.min.css so its woff2 fonts are embedded as data: URIs (and drop woff/ttf fallbacks)."""
import base64, pathlib, re, sys

res = pathlib.Path(sys.argv[1]); out = pathlib.Path(sys.argv[2])
css = (res / "katex.min.css").read_text()

def face(m):
    block = m.group(0)
    woff2 = re.search(r"url\((fonts/[^)]+\.woff2)\)", block).group(1)
    data = base64.b64encode((res / woff2).read_bytes()).decode()
    return re.sub(r"src:[^;}]+", f'src:url(data:font/woff2;base64,{data}) format("woff2")', block)

out.write_text(re.sub(r"@font-face\{[^}]+\}", face, css))
