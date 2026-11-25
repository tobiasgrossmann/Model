import re, sys

def parse(path):
    out, cur = {}, None
    for line in open(path, errors="replace"):
        line = line.rstrip("\n")
        m = re.match(r"^\[(\w+)[^\]]*\] \(([\d.]+)s\) (assistant|TOOL CALLS): ?(.*)", line)
        if m:
            cur = m.group(1)
            out[cur] = (m.group(3), m.group(4))
            continue
        if cur and (line.startswith("  ...") or line.startswith("[")):
            cur = None
            continue
        if cur and line.strip():
            k, t = out[cur]
            out[cur] = (k, t + " " + line.strip())
    return out

rnd, width = sys.argv[1], int(sys.argv[2])
names = sys.argv[3:]
data = {n: parse(f"raw_{n}_{rnd}.log") for n in names}
for k in data[names[0]]:
    for n in names:
        kind, txt = data[n].get(k, ("-", "MISSING"))
        print(f"{k} {n} [{kind}] {txt[:width]}")
    print()
