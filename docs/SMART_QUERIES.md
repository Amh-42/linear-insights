# Linear Smart Queries — Manager's Playbook

*25 ready-to-run Linear reports for product managers, GMs and CTOs: activity, leaderboards, team scorecards, risk flags, and workspace dashboards. Each one is a single command.*

---

## How this works

Every report is built on one Linear CLI command — `linear issue query` — which can filter across all teams, people, states and dates, and emit JSON. The "smart" part is piping that JSON through a little aggregation to get leaderboards, rollups and dashboards that Linear's UI doesn't give you directly.

You get them two ways:

- **The toolkit (recommended).** `source` the `linear-insights.sh` script once and call short commands like `lin_leaderboard` or `lin_summary`.
- **Raw one-liners.** Some reports below also show the underlying command, so you can run or tweak it without the script.

> Prerequisite: the Linear CLI installed and authenticated — run `lin_setup`, or see the [README](../README.md). Also needs `python3`.

## Install & load the toolkit

```bash
source /path/to/linear-insights/linear-insights.sh
lin_setup         # first time only
lin_help          # lists every command
```

To have it always available, add the `source` line to your `~/.zshrc` or `~/.bashrc`.

Most commands take an optional **number of days** (default 7, or your `LIN_DEFAULT_DAYS`): `lin_leaderboard 30` ranks the last 30 days.

## A note on dates and "this week"

- "This week" means **the last 7 days**, computed portably on macOS (BSD `date`) and Linux (GNU `date`).
- Linear's CLI can filter by `--created-after` (true creation date) and `--updated-after` (last change). There is no "completed-after" filter, so **"completed this week"** = issues currently in a *completed* state that were **updated** in the window. This is an accurate proxy in practice (completing an issue updates it), but an old issue re-touched this week can slip in. Treat completion counts as "very close," not audited to the minute.

---

# 1 · Activity & momentum

### 1. Who was active this week
**Answers:** who touched anything (created, updated, moved, commented) in the last N days.
```bash
lin_active_week            # or: lin_active_week 14
# raw:
linear issue query --all-teams --all-states --updated-after $(date -v-7d +%F) --limit 0 --json --no-pager \
 | python3 -c "import sys,json,collections;c=collections.Counter((i.get('assignee') or {}).get('displayName','(unassigned)') for i in json.load(sys.stdin)['nodes']);[print(f'{v:4d}  {u}') for u,v in c.most_common()]"
```

### 2. Everything completed this week
**Answers:** the full list of issues completed in the last N days, with team, owner and title.
```bash
lin_completed_week         # or: lin_completed_week 30
# raw:
linear issue query --all-teams --state completed --updated-after $(date -v-7d +%F) --limit 0 --json --no-pager
```

### 3. Completion leaderboard
**Answers:** who shipped the most this week — a ranked scoreboard by person.
```bash
lin_leaderboard            # or: lin_leaderboard 30
```
*Example:*
```
 1.   35  alice
 2.   15  bob
 3.   13  carol
```

### 4. Team completion rollup
**Answers:** how many issues each team completed this week.
```bash
lin_team_completed_week
```
*Example:* `ENG=64  RSH=40  GRO=15  DES=10`

### 5. Intake — new tasks created this week
**Answers:** how much new work landed, and on which teams (demand vs capacity).
```bash
lin_created_week
```

### 6. Net flow (created vs completed)
**Answers:** are we keeping up? Positive net = backlog growing.
```bash
lin_flow_week
```
*Example:* `Since 2026-07-04:  created=149  completed=129  net=20`

---

# 2 · Work in progress & risk

### 7. Everything in progress right now
**Answers:** every issue currently *started* (In Progress / In Review) across all teams.
```bash
lin_wip
```

### 8. WIP load per person
**Answers:** who has how many things open at once — spot overload or context-switching.
```bash
lin_wip_by_person
```

### 9. Stale / stuck work
**Answers:** started issues that haven't been updated in N days (default 14) — the quietly stuck ones.
```bash
lin_stale_wip              # or: lin_stale_wip 7
```
*Example:* `Stale WIP (no update in 14 d): 3 of 58 started`

### 10. Unassigned open work
**Answers:** open issues (triage/backlog/todo/started) with nobody assigned — coverage gaps.
```bash
lin_unassigned
```

### 11. Open high-priority items
**Answers:** every open Urgent/High issue and who owns it — the things that actually matter.
```bash
lin_high_priority
```

### 12. High-priority at risk
**Answers:** Urgent/High issues that are **unassigned or stale** — the escalation shortlist.
```bash
lin_priority_risk
```

---

# 3 · People

### 13. One person's snapshot
**Answers:** a single person's totals by status and what they're actively on.
```bash
lin_person alice           # defaults to $LIN_USERNAME if set
```
*Example:*
```
@alice — 249 issues total
   228  Done
     2  In Review
     1  In Progress
  Active now:
    ENG-675 - Ship the onboarding flow
```

### 14. Idle people this week
**Answers:** who has had **no activity** in the last N days (default 7).
```bash
lin_idle                   # or: lin_idle 14
```

### 15. One person's week
**Answers:** what a given person completed and is actively working on this week.
```bash
lin_my_week alice          # or: lin_my_week alice 14
```

---

# 4 · Teams & projects

### 16. Team scorecard
**Answers:** open / done / cancelled counts for every team, side by side.
```bash
lin_team_scorecard
```
*Example:*
```
TEAM     OPEN   DONE  CANCEL
ENG        90   1015      29
RSH        50    484      35
```

### 17. Project rollup with % done
**Answers:** issues per project and how far along each is (percentage complete).
```bash
lin_project_rollup
```
*Example:* `Mobile App  153/172  89%`

### 18. Completed this week by project
**Answers:** which projects saw movement this week.
```bash
lin_project_week
```

### 19. Cancelled-work audit
**Answers:** what got cancelled, broken down by team and by person — churn and scope-drop signal.
```bash
lin_canceled_audit
```

### 20. Active cycle progress
**Answers:** for a team's current cycle, how much is done vs remaining.
```bash
lin_cycle_progress ENG     # defaults to $LIN_DEFAULT_TEAM if set
```
*Example:* `ENG active cycle: 28 issues, 8 done (29%)`

---

# 5 · Leadership dashboards

### 21. Workspace summary dashboard
**Answers:** the whole workspace on one screen — totals by status, by team, and top projects.
```bash
lin_summary
```
*Example:*
```
WORKSPACE SUMMARY — 2476 issues
 By status: Done=2224, Backlog=53, In Progress=38, Todo=37, In Review=20 ...
 By team:   ENG=1134, RSH=569, MOB=292, GRO=274, EXP=144, DES=63
```

### 22. Weekly throughput trend
**Answers:** completions per ISO week over the last N days (default 56 = 8 weeks) as a text bar chart — momentum over time.
```bash
lin_throughput             # or: lin_throughput 90
```
*Example:*
```
2026-W26  250  ####################################...
2026-W27  143  #####################...
```

### 23. Backlog size & aging
**Answers:** backlog per team and the age of the oldest item — where work is piling up and rotting.
```bash
lin_backlog_aging
```

### 24. Search everything
**Answers:** every issue (and comment) mentioning a term — instant topic/incident lookup.
```bash
lin_search "billing"
lin_search "auth"
```

### 25. Everyone's week at a glance
**Answers:** the standing Monday-morning read — pair the activity list with the leaderboard.
```bash
lin_active_week ; echo ; lin_leaderboard
```
Combine any reports this way, or use the built-in digest:
```bash
lin_digest                 # flow + leaderboard + team rollup + stale WIP + priority risk
lin_export pdf digest      # same thing as a shareable PDF
```

## Exporting any report

Every command above can be written to a file with `lin_export` — the report
name is just the command without the `lin_` prefix, and its args pass through:

```bash
lin_export md leaderboard          # -> linear_leaderboard_<date>.md
lin_export pdf leaderboard 30      # last 30 days, straight to PDF
lin_export pdf team_scorecard
```

---

## Appendix — command index

| Command | Report |
|---|---|
| `lin_active_week [N]` | Who was active in last N days |
| `lin_completed_week [N]` | List completed in last N days |
| `lin_leaderboard [N]` | Completion ranking by person |
| `lin_team_completed_week [N]` | Completed by team |
| `lin_created_week [N]` | New issues (intake) by team |
| `lin_flow_week [N]` | Created vs completed (net) |
| `lin_wip` | Everything in progress now |
| `lin_wip_by_person` | WIP load per person |
| `lin_stale_wip [N=14]` | Started but idle N+ days |
| `lin_unassigned` | Open work with no owner |
| `lin_high_priority` | Open Urgent/High items |
| `lin_priority_risk` | High items unassigned or stale |
| `lin_person [user]` | One person's snapshot |
| `lin_idle [N]` | People with no activity in N days |
| `lin_my_week [user] [N]` | One person's week |
| `lin_team_scorecard` | Open/done/cancelled per team |
| `lin_project_rollup` | Issues per project + % done |
| `lin_project_week [N]` | Completed by project this week |
| `lin_canceled_audit` | What got cancelled, by whom |
| `lin_cycle_progress [TEAM]` | Active cycle done vs remaining |
| `lin_summary` | One-screen workspace dashboard |
| `lin_throughput [N=56]` | Weekly completion trend |
| `lin_backlog_aging` | Backlog size + age per team |
| `lin_search "<term>"` | Full-text search everywhere |
| `lin_digest [N]` | Combined weekly digest |
| `lin_export <md\|pdf> <report> [args]` | Any report → file |
| `lin_export_tasks [user]` | All of a user's issues → Markdown |
| `lin_pdf <file.md>` | Markdown → clean A4 PDF |

Run `lin_help` any time to print this list in the terminal.
