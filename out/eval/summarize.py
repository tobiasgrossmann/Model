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

rnd = sys.argv[1]
q4 = parse(f"raw_q4_k_m_{rnd}.log")
q8 = parse(f"raw_q8_0_{rnd}.log")
for k in q4:
    for name, d in (("q4", q4), ("q8", q8)):
        kind, txt = d.get(k, ("-", "MISSING"))
        print(f"{k} {name} [{kind}] {txt[:int(sys.argv[2])]}")
    print()
