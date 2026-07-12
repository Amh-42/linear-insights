# Export Guide — Turn Linear Issues into Documents

*Export your own issues — or the entire workspace, one Markdown document per person — with full titles, status, project, description, and every comment. Optionally convert to PDF.*

> Prerequisite: the Linear CLI installed and authenticated — run `lin_setup` from the toolkit, or see the [README](../README.md).

---

## 1 · Everyday commands

```bash
linear issue list                     # your open issues (default team)
linear issue list --all-states        # include Done / Canceled
linear issue list --team ENG          # a different team
linear issue view ENG-123             # one issue in full (description + comments)
linear issue start ENG-123            # move to "Started" and create a git branch
linear issue create                   # create a new issue (interactive)
linear issue url ENG-123              # print the web URL
```

The powerful one for exports is **`linear issue query`** — it filters across teams and people and can output JSON:

```bash
linear issue query --help             # see every filter
linear issue query --assignee yourname --all-teams --all-states --limit 0 --json
```

Key flags: `--assignee <username>`, `--all-teams`, `--all-states`, `--project "<name>"`, `--json`, `--limit 0` (unlimited).

---

## 2 · Export YOUR tasks into one document

The one-command way (from the toolkit):

```bash
lin_export_tasks               # every issue assigned to $LIN_USERNAME -> <user>_tasks.md
lin_export_tasks alice out.md  # someone else, custom output path
```

If you'd rather do it by hand (or tweak the filters), here is what that command
does. It lists all your issues across every team and dumps each one's full
detail (description + comments) into a single Markdown file.

```bash
# 1. Pick a working folder
mkdir -p ~/linear-export && cd ~/linear-export

# 2. Set YOUR Linear username (as shown by `linear issue view` -> "Assignee: @name")
ME="yourname"                          # or: ME="$LIN_USERNAME"

# 3. Get all your issue IDs across every team & state
linear issue query --assignee "$ME" --all-teams --all-states --limit 0 --json --no-pager \
  | python3 -c "import sys,json; [print(n['identifier']) for n in json.load(sys.stdin)['nodes']]" \
  > my_ids.txt
echo "You have $(wc -l < my_ids.txt) issues."

# 4. Fetch full detail for each into one file
: > my_tasks.md
while read -r ID; do
  printf '\n\n---\n\n' >> my_tasks.md
  linear issue view "$ID" --no-pager >> my_tasks.md 2>/dev/null
done < my_ids.txt

echo "Done -> ~/linear-export/my_tasks.md"
```

Open `my_tasks.md` in any Markdown viewer. That's it for the personal export.

---

## 3 · Export EVERYONE into one document per person

This produces a full set of per-user compilations (one `.md` per assignee) with a summary, an index by team, and every issue in full.

> A full-workspace export takes ~5–10 minutes for a few thousand issues.

### 3.1 · Set up a working folder and a fetch helper

```bash
mkdir -p ~/linear-export/views && cd ~/linear-export

# small helper: fetch one issue's detail into views/<ID>.md (skips if already done)
cat > fetch_one.sh <<'EOF'
#!/bin/sh
ID="$1"
[ -s "views/$ID.md" ] && exit 0
linear issue view "$ID" --no-pager > "views/$ID.md" 2>/dev/null || echo "FAIL $ID" >> fetch_fail.txt
EOF
chmod +x fetch_one.sh
```

### 3.2 · Pull every issue in the workspace (metadata + IDs)

```bash
linear issue query --all-teams --all-states --all-assignees --limit 0 --json --no-pager \
  > all_issues.json
```

Build the ID list and a metadata table:

```bash
python3 - <<'PY'
import json, csv
d = json.load(open("all_issues.json"))
nodes = d["nodes"]
with open("all_ids.txt","w") as f:
    for n in nodes: f.write(n["identifier"]+"\n")
with open("meta.tsv","w",newline="") as f:
    w = csv.writer(f, delimiter="\t")
    for n in nodes:
        a = n.get("assignee")
        assignee = a["displayName"] if a else "(unassigned)"
        team  = (n.get("team")  or {}).get("key","")
        state = (n.get("state") or {}).get("name","")
        proj  = (n.get("project") or {}).get("name","") or "—"
        cyc   = n.get("cycle") or {}
        cycle = (("Cycle %s"%cyc["number"]) if cyc.get("number") else (cyc.get("name") or "—"))
        pr    = n.get("priorityLabel") or "—"
        w.writerow([n["identifier"], assignee, team, state, proj, cycle, pr, n["title"]])
print("issues:", len(nodes))
PY
```

### 3.3 · Fetch full detail for every issue (parallel)

```bash
: > fetch_fail.txt
xargs -P 8 -n 1 ./fetch_one.sh < all_ids.txt
echo "fetched: $(ls views | wc -l) / $(wc -l < all_ids.txt) ; failures: $(wc -l < fetch_fail.txt)"

# retry any failures once
sed 's/^FAIL //' fetch_fail.txt | sort -u > retry.txt; : > fetch_fail.txt
while read -r ID; do [ -z "$ID" ] && continue; rm -f "views/$ID.md"; \
  linear issue view "$ID" --no-pager > "views/$ID.md" 2>/dev/null; done < retry.txt
echo "still empty: $(find views -size 0 | wc -l)"
```

`-P 8` runs 8 fetches at once. If you hit rate-limit errors, lower it to `-P 4`.

### 3.4 · Build one Markdown document per person

Save this as `compile_all.py` in `~/linear-export`, then run `python3 compile_all.py`.

```python
import os, re, csv, datetime, collections

HERE = os.path.expanduser("~/linear-export")
DST  = os.path.join(HERE, "Task_Compilations")
os.makedirs(DST, exist_ok=True)
today = datetime.date.today().isoformat()

rows = [r for r in csv.reader(open(os.path.join(HERE,"meta.tsv")), delimiter="\t")]
by_user = collections.defaultdict(list)
for r in rows:
    if len(r) < 8: continue
    d = dict(id=r[0], assignee=r[1], team=r[2], state=r[3],
             project=r[4], cycle=r[5], priority=r[6], title=r[7])
    d["num"] = int(r[0].split("-")[1])
    by_user[r[1]].append(d)

state_order = ["In Progress","In Review","Todo","Backlog","Triage","Done","Canceled"]
skey = lambda s: state_order.index(s) if s in state_order else 99

def clean_pri(v):
    v = v.strip()
    if "█" in v: return "Medium/High"
    if "▄" in v or "▆" in v: return "Low"
    return "—" if v in ("---","") else v

def load_view(iid):
    p = os.path.join(HERE, "views", iid + ".md")
    return open(p).read().strip() if os.path.exists(p) and os.path.getsize(p) else None

slug = lambda name: re.sub(r"[^A-Za-z0-9._-]", "_", name)

def make_doc(user, items):
    tc = collections.Counter(i["team"] for i in items)
    sc = collections.Counter(i["state"] for i in items)
    pc = collections.Counter(i["project"] for i in items if i["project"] not in ("—",""))
    teams = [t for t,_ in tc.most_common()]
    L = []; A = L.append
    A(f"# {user} — Linear Task Compilation"); A("")
    A(f"*Every Linear issue assigned to @{user} — titles, status, projects, descriptions, and comments. Compiled from the Linear CLI.*"); A("")
    A(f"Author: {user}"); A(f"Status: Compiled {today}"); A("Category: Work log"); A(""); A("---"); A("")
    A("## Overview"); A("")
    A(f"All **{len(items)} Linear issues** assigned to @{user} across every team and state."); A("")
    A("### By team"); A(""); A("| Team | Issues |"); A("|---|---|")
    for t,c in tc.most_common(): A(f"| {t} | {c} |")
    A(f"| **Total** | **{len(items)}** |"); A("")
    A("### By status"); A(""); A("| Status | Issues |"); A("|---|---|")
    for s in sorted(sc, key=skey): A(f"| {s} | {sc[s]} |")
    A("")
    if pc:
        A("### By project"); A(""); A("| Project | Issues |"); A("|---|---|")
        for p,c in pc.most_common(): A(f"| {p} | {c} |")
        A("")
    A("---"); A("")
    active = [i for i in items if i["state"] in state_order[:5]]
    if active:
        A("## Currently active (not yet Done)"); A("")
        A("| ID | Title | State | Project |"); A("|---|---|---|---|")
        for i in sorted(active, key=lambda x:(skey(x["state"]), -x["num"])):
            A(f"| {i['id']} | {i['title']} | {i['state']} | {i['project']} |")
        A(""); A("---"); A("")
    A("## Full index (by team, newest first)"); A("")
    for t in teams:
        A(f"### {t} — {tc[t]} issues"); A("")
        A("| ID | Title | State | Project | Cycle |"); A("|---|---|---|---|---|")
        for i in sorted([x for x in items if x["team"]==t], key=lambda x:-x["num"]):
            A(f"| {i['id']} | {i['title']} | {i['state']} | {i['project']} | {i['cycle']} |")
        A("")
    A("---"); A(""); A("# Full issue detail"); A("")
    for t in teams:
        A(f"## Team {t}"); A("")
        for i in sorted([x for x in items if x["team"]==t], key=lambda x:-x["num"]):
            v = load_view(i["id"])
            if v:
                v = re.sub(r"\*\*Priority:\*\*\s*([^|\n]+)", lambda m:"**Priority:** "+clean_pri(m.group(1)), v)
                v = re.sub(r"^#\s", "### ", v, flags=re.M)
                v = re.sub(r"^##\s", "#### ", v, flags=re.M)
                A(v)
            else:
                A(f"### {i['id']}: {i['title']}"); A(""); A("_(detail unavailable)_")
            A(""); A("---"); A("")
    return "\n".join(L)

index = []
for user, items in sorted(by_user.items(), key=lambda kv:-len(kv[1])):
    if user == "(unassigned)": continue
    open(os.path.join(DST, slug(user)+".md"), "w").write(make_doc(user, items))
    index.append((user, len(items)))
    print(f"wrote {slug(user)}.md ({len(items)} issues)")

L = ["# Team Task Compilations — Index", "",
     f"*Per-user Linear task compilations, compiled {today}.*", "", "---", "",
     "| User | Issues | Document |", "|---|---|---|"]
for u,c in index: L.append(f"| @{u} | {c} | {slug(u)}.md |")
open(os.path.join(DST,"_INDEX.md"),"w").write("\n".join(L))
print("wrote _INDEX.md —", len(index), "users")
```

You now have one Markdown file per person in `~/linear-export/Task_Compilations/`, plus `_INDEX.md`.

---

## 4 · Optional — turn the docs into PDFs

Use the converter that ships with this repo (`md2pdf.py`, or the `lin_pdf`
wrapper). It needs Google Chrome or Chromium installed; the intermediate HTML
is created in a temp file and deleted automatically once the PDF is ready.

One document:

```bash
lin_pdf ~/linear-export/Task_Compilations/yourname.md
```

All of them at once:

```bash
for f in ~/linear-export/Task_Compilations/*.md; do lin_pdf "$f"; done
```

Each PDF is written next to its `.md`. Set the cover brand line with
`LIN_PDF_BRAND` (or `--brand "My Team"`). If you don't need PDFs, the Markdown
files are complete on their own.

---

## 5 · Troubleshooting

| Symptom | Fix |
|---|---|
| `xargs: command line cannot be assembled, too long` | Use the `fetch_one.sh` helper as shown (relative paths) rather than a long inline command. |
| Rate-limit errors during fetch | Lower parallelism: `xargs -P 4` instead of `-P 8`. |
| A person has two docs (e.g. `alice` and `alice.smith`) | Those are two separate Linear accounts. Merge manually if they're the same person. |
| Empty `views/<ID>.md` files | Re-run the retry loop in step 3.3. |
