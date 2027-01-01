#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""notices.py: THIRD-PARTY-NOTICES.txt is made from parts.json, the list of the parts by others in the cores.

  notices.py write     write the text again after a change of parts.json
  notices.py check     is the text the one of parts.json?

"port export" calls add(): the notices in a core's HDL files go into parts.json, and the text is written again."""
import collections, fnmatch, json, os, re, sys, textwrap

HERE = os.path.dirname(os.path.abspath(__file__))
PARTS, TEXT = os.path.join(HERE, "parts.json"), os.path.join(HERE, "THIRD-PARTY-NOTICES.txt")
HDL = re.compile(r"\.(v|sv|svh|vh|vhd|vhdl|inc)$", re.I)
NOT_BUILT = re.compile(r"(sys|docs|tb|sim|verilator|tests?|de25/(baseline|ip))/")
# how a licence begins; its last words
START = [("BSD style", r"^\W*Redistributions? (and use )?"), ("MIT", r"Permission is hereby granted"), ("ISC", r"Permission to use, copy"),
         ("Terms of the author", r"Feel free to use|non-?commercial use|^\W*Educational use only"), ("Apache License 2.0", r"Licensed (to the|under the) Apache"),
         ("Creative Commons", r"Creative Commons|\bCC[- ]BY\b"), ("CERN Open Hardware Licence", r"CERN[- ]O|Solderpad"),
         ("Mozilla Public License 2.0", r"Mozilla Public")]
END = re.compile(r"POSSIBILITY OF|SUCH DAMAGE|DEALINGS IN|OF THIS SOFTWARE|THE SOFTWARE\.\s*$")
RIGHTS = re.compile(r"all rights reserved", re.I)
COPYRIGHT = re.compile(r"copyright|\(c\)|©|all rights reserved", re.I)
NOT_A_LINE = re.compile(r"must retain|this list of|copyright hold|copyright notice", re.I)


def norm(lines):
    return re.sub(r"\W+", " ", " ".join(lines)).strip().lower()


def comments(text):
    """the comments of an HDL file as lists of lines, without the marks"""
    found, cur, raw, block = [], [], [], False
    for line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        s = line.strip()
        if s.startswith("/*") and not block:
            block, line, raw = True, line.replace("/*", "", 1), []
        if block:
            raw.append(line.split("*/")[0])
            if "*/" in line:
                full = [x for x in raw if x.strip()]
                stars = full and sum(x.strip()[0] == "*" for x in full) >= 0.8 * len(full)
                cur += [(re.sub(r"^\s*\*+ ?", "", x, count=1) if stars else x).rstrip(" *") for x in raw]
                block = False
            continue
        m = re.match(r"\s*(?://+|--+|#+)[!*]? ?(.*)$", line)
        if m:
            cur.append(re.sub(r"[\s/#*=-]*(--|//|#|\*)\s*$", "", m[1]).rstrip())
        elif not s and cur:
            cur.append("")
        elif cur and not s.startswith("`"):
            found.append(cur)
            cur = []
    return found + [cur] if cur else found


def notices(text):
    """[(kind, copyright lines, licence text, the whole comment)] of one file"""
    found = []
    for c in comments(text):
        i = 0
        while i < len(c):
            after = c[i + 1] if i + 1 < len(c) else ""
            kind = next((k for k, rx in START if re.search(rx, c[i], re.I)
                         or re.search(rx, c[i] + " " + after, re.I) and not re.search(rx, after, re.I)), None)
            if kind:
                last = i
                if kind in ("BSD style", "MIT", "ISC"):
                    for k in range(i, min(i + 70, len(c))):
                        if END.search(c[k]):
                            last = k
                        if k - last > 12 and last > i:
                            break
                    if last + 1 < len(c) and re.search(r"SUCH$|THE$|POSSIBILITY OF$", c[last]):
                        last += 1
                if last == i:      # to the end of the paragraph
                    while last + 1 < len(c) and c[last + 1].strip():
                        last += 1
                lines = [re.sub(r"\s+", " ", x).strip(" \t/*#-") for x in c[:i] if COPYRIGHT.search(x) and not NOT_A_LINE.search(x)]
                found.append((kind, lines, c[i:last + 1], norm(c)))
                i = last
            i += 1
    return found


def used(files):
    """the HDL files that a project's lists name; files: {path: bytes}"""
    lists = b" ".join(b for p, b in files.items() if p.endswith((".qip", ".qsf", ".tcl", ".f")) or HDL.search(p))
    names = set(re.findall(r"[\w.-]+\.(?:svh|sv|vhdl|vhd|vh|v|inc)\b", lists.decode("latin1")))
    return [p for p in sorted(files) if HDL.search(p) and not NOT_BUILT.match(p) and p.split("/")[-1] in names]


def add(core, files, url, data=None, say=print):
    """put a core's notices into the list; files: {path: bytes}"""
    data = data or json.load(open(PARTS))
    was = json.dumps(data)
    for path in used(files):
        if path.split("/")[-1] in data["skip"].get(core, []):
            continue
        try:
            text = files[path].decode("utf8")
        except UnicodeDecodeError:
            text = files[path].decode("latin1")
        name, found = path.split("/")[-1], notices(text)
        for kind, lines, words, whole in found:
            key = norm(words)
            same = [t for t in data["texts"] if norm(t["text"].split("\n")) in whole]
            t = next((t for t in same if key.startswith(norm(t["text"].split("\n")))), same[0] if same else None)
            own = {l for l in lines if not RIGHTS.match(l)}
            if t is None:
                if kind not in ("BSD style", "MIT", "ISC") and not own and core in str(data):
                    continue           # words about a licence, not a licence
                t = {"title": kind, "text": textwrap.dedent("\n".join(words).expandtabs(4)).strip("\n"), "parts": []}
                data["texts"].append(t)
                say("%s: %s: a licence text that is new here (%s)" % (core, path, kind))
            here = [p for p in t["parts"] if own & set(p["lines"])] or [p for p in t["parts"] if name in p["files"]]
            p = next((p for p in here if name in p["files"]), here[0] if here else None)
            if p is None:
                p = {"name": name, "author": "; ".join(sorted(own)) or "not named", "address": url, "cores": [], "files": [], "lines": []}
                t["parts"].append(p)
                say("%s: %s: a new part; give it a name, author and address in LICENSES/parts.json" % (core, path))
            if core not in p["cores"]:
                p["cores"].append(core)
                p["files"] += [name] if name not in p["files"] else []
                p["lines"] += [l for l in lines if l not in p["lines"] and not (RIGHTS.match(l) and any(map(RIGHTS.match, p["lines"])))]
        if found:
            continue
        for t in data["texts"]:        # parts whose files have no notice
            for p in t["parts"]:
                if core not in p["cores"] and any(fnmatch.fnmatch(name, g) for g in p.get("known_by", [])):
                    p["cores"].append(core)
        m = re.search(r"SPDX-License-Identifier:\s*([\w.-]+)", text)
        if m and "GPL" not in m[1] and not any(name in p["files"] and core in p["cores"] for t in data["texts"] for p in t["parts"]) \
                and not any(core in n["cores"] for n in data["named"]):
            say("%s: %s names %s and has no text: find it and add it to LICENSES/parts.json" % (core, path, m[1]))
    if json.dumps(data) != was:
        say("LICENSES: the notices of %s are added" % core)
    return data


def save(data):
    for t in data["texts"]:
        for p in t["parts"]:
            p["cores"].sort(key=lambda x: (x.lower(), x))
            p["files"].sort(key=lambda x: (x.lower(), x))
    with open(PARTS, "w", encoding="utf8") as f:
        f.write(json.dumps(data, indent=1, ensure_ascii=False) + "\n")
    with open(TEXT, "w", encoding="utf8") as f:
        f.write(render(data))


def render(data):
    line, out = "=" * 100, []

    def item(head, text):
        out.append(textwrap.fill(text, 118, initial_indent=head, subsequent_indent=" " * len(head), break_long_words=False, break_on_hyphens=False))

    def head(title):
        out.append("\n%s\n%s\n%s" % (line, title, line))

    out += [data["head"], "\nContents\n"]
    for n, t in enumerate(data["texts"], 1):
        item("%4d  " % n, "%s: %s" % (t["title"], "; ".join(p["name"] for p in t["parts"])))
    out.append("      Parts that only name a licence\n      The Apache License, version 2.0")
    for n, t in enumerate(data["texts"], 1):
        head("%d. %s" % (n, t["title"]))
        for p in t["parts"]:
            out.append("")
            item("* ", p["name"])
            item("  Author:   ", p["author"])
            item("  Address:  ", p["address"])
            for note in p.get("notes", []):
                item("  Text:     ", note)
            if p["cores"]:
                item("  Cores:    ", ", ".join(p["cores"]))
            if p.get("jotego"):
                item("  Jotego:   ", ", ".join(p["jotego"]))
            item("  Files:    ", ", ".join(p["files"]))
            out += ["    " + l for l in sorted(p["lines"], key=lambda l: bool(RIGHTS.match(l)))]
        out += ["\nThe text:\n", textwrap.indent(t["text"], "    ")]
    head("Parts that only name a licence")
    out.append("\nThe files name the licence, but no text was found in them or in the project they come from.\n")
    for p in data["named"]:
        item("* ", p["name"])
        item("  Named:    ", p["named"])
        item("  Address:  ", p["address"])
        item("  Cores:    ", ", ".join(p["cores"]))
        out.append("")
    out += ["%s\nThe Apache License, version 2.0\n%s\n" % (line, line), data["apache"]]
    return "\n".join(l.rstrip() for l in "\n".join(out).split("\n")) + "\n"


def current():
    return open(TEXT, encoding="utf8").read() == render(json.load(open(PARTS, encoding="utf8")))


if __name__ == "__main__":
    if sys.argv[1:] == ["write"]:
        save(json.load(open(PARTS, encoding="utf8")))
    elif sys.argv[1:] == ["check"]:
        sys.exit(None if current() else "THIRD-PARTY-NOTICES.txt is not the text of parts.json: run LICENSES/notices.py write")
    else:
        sys.exit(__doc__)
