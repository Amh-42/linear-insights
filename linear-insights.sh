#!/usr/bin/env bash
# linear-insights.sh — smart Linear queries for PMs, GMs and CTOs.
#
# Usage:
#   source linear-insights.sh     # load the toolkit into your shell
#   lin_setup                     # first-time interactive setup (install, auth, config)
#   lin_help                      # list every command
#
# Requires: bash or zsh, python3, and the linear CLI (schpet/linear-cli).
# `lin_setup` walks you through installing and authenticating everything.
#
# Works on macOS (BSD date) and Linux (GNU date).

export CLICOLOR=0 NO_COLOR=1

# ---- configuration ------------------------------------------------------------
# Values live in ~/.config/linear-insights/config (created by `lin_setup`) and can
# be overridden per-shell with environment variables:
#   LIN_DEFAULT_TEAM   default team key for lin_cycle_progress (e.g. ENG)
#   LIN_USERNAME       your Linear username, default for lin_person / lin_my_week
#   LIN_DEFAULT_DAYS   default window in days for the weekly reports (default 7)
#   LIN_PDF_BRAND      brand line printed on PDF covers by md2pdf.py

LIN_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/linear-insights"
LIN_CONFIG_FILE="$LIN_CONFIG_DIR/config"
[ -f "$LIN_CONFIG_FILE" ] && . "$LIN_CONFIG_FILE"
LIN_DEFAULT_DAYS="${LIN_DEFAULT_DAYS:-7}"

# Directory this script lives in (bash and zsh), so lin_pdf can find md2pdf.py.
if [ -n "${BASH_SOURCE:-}" ]; then
  LIN_INSIGHTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
elif [ -n "${ZSH_VERSION:-}" ]; then
  LIN_INSIGHTS_DIR="$(cd "$(dirname "${(%):-%N}")" && pwd)"
else
  LIN_INSIGHTS_DIR="$(pwd)"
fi

# ---- internal helpers ----------------------------------------------------------

_days_ago() {                  # date N days ago as YYYY-MM-DD, BSD or GNU date
  local n="${1:-$LIN_DEFAULT_DAYS}"
  if date -v-1d +%F >/dev/null 2>&1; then
    date -v-"$n"d +%F
  else
    date -d "-$n days" +%F
  fi
}

_require_linear() {            # fail with a helpful message if the CLI is missing
  command -v linear >/dev/null 2>&1 && return 0
  echo "The 'linear' CLI is not installed. Run 'lin_setup' (or: brew install schpet/tap/linear)." >&2
  return 1
}

_q() { _require_linear || return 1; linear issue query --all-teams --limit 0 --json --no-pager "$@"; }
_OPEN=(--state triage --state backlog --state unstarted --state started)

# ---- 0. Setup & environment ----------------------------------------------------

lin_doctor() {                 # check that everything this toolkit needs is in place
  local ok=1
  if command -v linear >/dev/null 2>&1; then
    echo "ok    linear CLI: $(linear --version 2>/dev/null | head -1)"
  else
    echo "MISS  linear CLI not found — run: lin_setup"; ok=0
  fi
  if command -v python3 >/dev/null 2>&1; then
    echo "ok    python3: $(python3 --version 2>&1)"
  else
    echo "MISS  python3 not found — install Python 3"; ok=0
  fi
  if command -v linear >/dev/null 2>&1; then
    if linear team list >/dev/null 2>&1; then
      echo "ok    authenticated (linear team list works)"
    else
      echo "MISS  not authenticated — run: lin_auth login"; ok=0
    fi
  fi
  if [ -f "$LIN_CONFIG_FILE" ]; then
    echo "ok    config: $LIN_CONFIG_FILE (team=${LIN_DEFAULT_TEAM:-unset}, user=${LIN_USERNAME:-unset}, days=$LIN_DEFAULT_DAYS)"
  else
    echo "note  no config file yet — run: lin_setup (optional, commands still work)"
  fi
  [ "$ok" = 1 ] && echo "All good." || echo "Fix the MISS lines above, then re-run lin_doctor."
}

lin_auth() {                   # auth wrapper:  lin_auth login | lin_auth status
  _require_linear || return 1
  case "${1:-login}" in
    login)
      echo "You need a Linear personal API key."
      echo "Create one at: https://linear.app/settings/account/security"
      echo "(You must be a workspace member — guests can't create keys.)"
      echo
      linear auth login
      echo
      if linear team list >/dev/null 2>&1; then
        echo "Authenticated. Teams:"
        linear team list
      else
        echo "Login did not verify — check the key and try 'lin_auth login' again." >&2
        return 1
      fi
      ;;
    status)
      if linear team list >/dev/null 2>&1; then
        echo "Authenticated."
      else
        echo "Not authenticated. Run: lin_auth login"; return 1
      fi
      ;;
    *) echo "usage: lin_auth [login|status]"; return 1 ;;
  esac
}

lin_setup() {                  # first-time interactive setup: install, auth, config
  echo "== linear-insights setup =="

  # 1. Linear CLI
  if ! command -v linear >/dev/null 2>&1; then
    echo "The 'linear' CLI (schpet/linear-cli) is not installed."
    if command -v brew >/dev/null 2>&1; then
      printf "Install it now with Homebrew? [Y/n] "
      read -r ans
      case "$ans" in
        [nN]*) echo "Skipped. Install later with: brew install schpet/tap/linear" ;;
        *) brew install schpet/tap/linear || { echo "Install failed." >&2; return 1; } ;;
      esac
    else
      echo "Homebrew not found. Install the CLI manually:"
      echo "  macOS/Linux (brew):  brew install schpet/tap/linear"
      echo "  other:               https://github.com/schpet/linear-cli#installation"
      return 1
    fi
  fi
  command -v linear >/dev/null 2>&1 || return 1
  echo "linear CLI: $(linear --version 2>/dev/null | head -1)"

  # 2. Authentication
  if ! linear team list >/dev/null 2>&1; then
    lin_auth login || return 1
  else
    echo "Already authenticated."
  fi

  # 3. Ask for the values everything else defaults to.
  echo
  echo "Your teams:"
  linear team list 2>/dev/null
  echo
  printf "Default team key (e.g. ENG) [%s]: " "${LIN_DEFAULT_TEAM:-}"
  read -r team; team="${team:-${LIN_DEFAULT_TEAM:-}}"
  printf "Your Linear username (for lin_person / lin_my_week) [%s]: " "${LIN_USERNAME:-}"
  read -r user; user="${user:-${LIN_USERNAME:-}}"
  printf "Default report window in days [%s]: " "$LIN_DEFAULT_DAYS"
  read -r days; days="${days:-$LIN_DEFAULT_DAYS}"
  printf "PDF cover brand line [%s]: " "${LIN_PDF_BRAND:-Linear Insights}"
  read -r brand; brand="${brand:-${LIN_PDF_BRAND:-Linear Insights}}"

  mkdir -p "$LIN_CONFIG_DIR"
  {
    echo "# linear-insights configuration — sourced by linear-insights.sh"
    echo "LIN_DEFAULT_TEAM=\"$team\""
    echo "LIN_USERNAME=\"$user\""
    echo "LIN_DEFAULT_DAYS=\"$days\""
    echo "LIN_PDF_BRAND=\"$brand\""
  } > "$LIN_CONFIG_FILE"
  LIN_DEFAULT_TEAM="$team" LIN_USERNAME="$user" LIN_DEFAULT_DAYS="$days" LIN_PDF_BRAND="$brand"
  echo "Saved $LIN_CONFIG_FILE"

  # 4. The linear CLI itself wants a default team + sort order in its own config,
  #    otherwise `linear issue list` errors. Offer to write it.
  local lin_toml="${XDG_CONFIG_HOME:-$HOME/.config}/linear/linear.toml"
  if [ ! -f "$lin_toml" ] && [ -n "$team" ]; then
    printf "Write linear CLI config (%s) with team_id=%s? [Y/n] " "$lin_toml" "$team"
    read -r ans
    case "$ans" in
      [nN]*) : ;;
      *)
        mkdir -p "$(dirname "$lin_toml")"
        printf 'team_id = "%s"\nissue_sort = "priority"\n' "$team" > "$lin_toml"
        echo "Saved $lin_toml"
        ;;
    esac
  fi

  echo
  echo "Setup done. Run 'lin_doctor' to verify, 'lin_help' to see all commands."
  echo "Tip: add this to your shell profile so the toolkit is always available:"
  echo "  source $LIN_INSIGHTS_DIR/linear-insights.sh"
}

# ---- 1. Activity & momentum -------------------------------------------------

lin_active_week() {            # who touched anything in the last N days (default 7)
  local d; d=$(_days_ago "${1:-$LIN_DEFAULT_DAYS}")
  _q --all-states --updated-after "$d" | python3 -c "
import sys,json,collections
n=json.load(sys.stdin)['nodes']
c=collections.Counter((i.get('assignee') or {}).get('displayName','(unassigned)') for i in n)
print(f'Active people since $d ({len(n)} issues touched):')
[print(f'{v:4d}  {u}') for u,v in c.most_common()]"
}

lin_completed_week() {         # list issues completed in the last N days (default 7)
  local d; d=$(_days_ago "${1:-$LIN_DEFAULT_DAYS}")
  _q --state completed --updated-after "$d" | python3 -c "
import sys,json
n=json.load(sys.stdin)['nodes']
print(f'Completed since $d: {len(n)}')
for i in sorted(n,key=lambda x:x['updatedAt'],reverse=True):
    print(' ',i['identifier'],(i.get('team') or {}).get('key','?'),'-',(i.get('assignee') or {}).get('displayName','(none)'),'-',i['title'][:60])"
}

lin_leaderboard() {            # completed-this-week ranking by person (default 7 days)
  local d; d=$(_days_ago "${1:-$LIN_DEFAULT_DAYS}")
  _q --state completed --updated-after "$d" | python3 -c "
import sys,json,collections
c=collections.Counter((i.get('assignee') or {}).get('displayName','(unassigned)') for i in json.load(sys.stdin)['nodes'])
print(f'Completion leaderboard since $d:')
[print(f'{r:2d}. {v:4d}  {u}') for r,(u,v) in enumerate(c.most_common(),1)]"
}

lin_team_completed_week() {    # completed-this-week rollup by team (default 7 days)
  local d; d=$(_days_ago "${1:-$LIN_DEFAULT_DAYS}")
  _q --state completed --updated-after "$d" | python3 -c "
import sys,json,collections
c=collections.Counter((i.get('team') or {}).get('key','?') for i in json.load(sys.stdin)['nodes'])
print(f'Completed by team since $d:')
[print(f'{v:4d}  {t}') for t,v in c.most_common()]"
}

lin_created_week() {           # intake: new issues created in the last N days (default 7)
  local d; d=$(_days_ago "${1:-$LIN_DEFAULT_DAYS}")
  _q --all-states --created-after "$d" | python3 -c "
import sys,json,collections
n=json.load(sys.stdin)['nodes']
c=collections.Counter((i.get('team') or {}).get('key','?') for i in n)
print(f'Created since $d: {len(n)} total')
[print(f'{v:4d}  {t}') for t,v in c.most_common()]"
}

lin_flow_week() {              # net flow: created vs completed in the last N days (default 7)
  local d; d=$(_days_ago "${1:-$LIN_DEFAULT_DAYS}")
  local created completed
  created=$(_q --all-states --created-after "$d" | python3 -c "import sys,json;print(len(json.load(sys.stdin)['nodes']))")
  completed=$(_q --state completed --updated-after "$d" | python3 -c "import sys,json;print(len(json.load(sys.stdin)['nodes']))")
  echo "Since $d:  created=$created  completed=$completed  net=$((created-completed))"
}

# ---- 2. Work in progress & risk ---------------------------------------------

lin_wip() {                    # everything currently started (In Progress / In Review)
  _q --state started | python3 -c "
import sys,json
n=json.load(sys.stdin)['nodes']
print(f'In progress now: {len(n)}')
for i in n: print(' ',i['identifier'],(i.get('state') or {}).get('name',''),'-',(i.get('assignee') or {}).get('displayName','(none)'),'-',i['title'][:55])"
}

lin_wip_by_person() {          # WIP load per person (spot overload)
  _q --state started | python3 -c "
import sys,json,collections
c=collections.Counter((i.get('assignee') or {}).get('displayName','(unassigned)') for i in json.load(sys.stdin)['nodes'])
print('Open WIP per person:')
[print(f'{v:3d}  {u}') for u,v in c.most_common()]"
}

lin_stale_wip() {              # started but not updated in N days (default 14) — stuck work
  local n="${1:-14}"
  _q --state started | python3 -c "
import sys,json,datetime
cut=datetime.datetime.now(datetime.timezone.utc)-datetime.timedelta(days=$n)
d=json.load(sys.stdin)['nodes']
s=[i for i in d if datetime.datetime.fromisoformat(i['updatedAt'].replace('Z','+00:00'))<cut]
print(f'Stale WIP (no update in $n d): {len(s)} of {len(d)} started')
for i in sorted(s,key=lambda x:x['updatedAt']):
    print(' ',i['identifier'],i['updatedAt'][:10],(i.get('assignee') or {}).get('displayName','(none)'),'-',i['title'][:50])"
}

lin_unassigned() {             # open work with nobody on it
  _require_linear || return 1
  linear issue query --all-teams --limit 0 --json --no-pager --unassigned "${_OPEN[@]}" | python3 -c "
import sys,json,collections
n=json.load(sys.stdin)['nodes']
c=collections.Counter((i.get('team') or {}).get('key','?') for i in n)
print(f'Unassigned open issues: {len(n)}')
[print(f'{v:4d}  {t}') for t,v in c.most_common()]"
}

lin_high_priority() {          # open Urgent/High items (the things that matter)
  _require_linear || return 1
  linear issue query --all-teams --limit 0 --json --no-pager "${_OPEN[@]}" | python3 -c "
import sys,json
h=[i for i in json.load(sys.stdin)['nodes'] if i.get('priorityLabel') in ('Urgent','High')]
rank={'Urgent':0,'High':1}
print(f'Open high/urgent: {len(h)}')
for i in sorted(h,key=lambda x:rank[x['priorityLabel']]):
    print(f\"  {i['priorityLabel']:6} {i['identifier']:9} {(i.get('assignee') or {}).get('displayName','(none)'):16} {i['title'][:50]}\")"
}

lin_priority_risk() {          # high/urgent that are unassigned OR stale (>14d) — needs attention
  _require_linear || return 1
  linear issue query --all-teams --limit 0 --json --no-pager "${_OPEN[@]}" | python3 -c "
import sys,json,datetime
cut=datetime.datetime.now(datetime.timezone.utc)-datetime.timedelta(days=14)
r=[]
for i in json.load(sys.stdin)['nodes']:
    if i.get('priorityLabel') not in ('Urgent','High'): continue
    unassigned=not i.get('assignee')
    stale=datetime.datetime.fromisoformat(i['updatedAt'].replace('Z','+00:00'))<cut
    if unassigned or stale:
        r.append((i,'unassigned' if unassigned else '', 'stale' if stale else ''))
print(f'High-priority at risk: {len(r)}')
for i,u,s in r: print(' ',i['priorityLabel'],i['identifier'],(u+' '+s).strip(),'-',i['title'][:50])"
}

# ---- 3. People --------------------------------------------------------------

lin_person() {                 # snapshot for one person:  lin_person <username>
  local u="${1:-$LIN_USERNAME}"
  [ -z "$u" ] && { echo "usage: lin_person <username>  (or set LIN_USERNAME via lin_setup)"; return 1; }
  _require_linear || return 1
  linear issue query --all-teams --all-states --assignee "$u" --limit 0 --json --no-pager | python3 -c "
import sys,json,collections
n=json.load(sys.stdin)['nodes']
sc=collections.Counter((i.get('state') or {}).get('name','') for i in n)
print(f'@$u — {len(n)} issues total')
for s,v in sc.most_common(): print(f'  {v:4d}  {s}')
act=[i for i in n if (i.get('state') or {}).get('type')=='started']
if act:
    print('  Active now:')
    for i in act: print('   ',i['identifier'],'-',i['title'][:55])"
}

lin_idle() {                   # people with NO activity in the last N days (default 7)
  local d; d=$(_days_ago "${1:-$LIN_DEFAULT_DAYS}")
  local all active
  all=$(_q --all-states | python3 -c "import sys,json;print('|'.join(sorted({(i.get('assignee') or {}).get('displayName','') for i in json.load(sys.stdin)['nodes'] if i.get('assignee')})))")
  active=$(_q --all-states --updated-after "$d" | python3 -c "import sys,json;print('|'.join(sorted({(i.get('assignee') or {}).get('displayName','') for i in json.load(sys.stdin)['nodes'] if i.get('assignee')})))")
  python3 -c "
a=set('''$all'''.split('|'))-{''}; b=set('''$active'''.split('|'))-{''}
idle=sorted(a-b)
print(f'No activity since $d ({len(idle)}):')
[print('  ',u) for u in idle]"
}

# ---- 4. Teams & projects ----------------------------------------------------

lin_team_scorecard() {         # per team: open / done / canceled
  _q --all-states | python3 -c "
import sys,json,collections
n=json.load(sys.stdin)['nodes']
t=collections.defaultdict(lambda:collections.Counter())
for i in n:
    k=(i.get('team') or {}).get('key','?'); ty=(i.get('state') or {}).get('type','')
    bucket='done' if ty=='completed' else 'canceled' if ty=='canceled' else 'open'
    t[k][bucket]+=1
print(f'{\"TEAM\":6}{\"OPEN\":>7}{\"DONE\":>7}{\"CANCEL\":>8}')
for k in sorted(t,key=lambda x:-sum(t[x].values())):
    c=t[k]; print(f'{k:6}{c[\"open\"]:7}{c[\"done\"]:7}{c[\"canceled\"]:8}')"
}

lin_project_rollup() {         # issues per project with % done
  _q --all-states | python3 -c "
import sys,json,collections
n=json.load(sys.stdin)['nodes']
p=collections.defaultdict(lambda:collections.Counter())
for i in n:
    name=(i.get('project') or {}).get('name','(none)') or '(none)'
    p[name]['total']+=1
    if (i.get('state') or {}).get('type')=='completed': p[name]['done']+=1
print(f'{\"PROJECT\":38}{\"DONE\":>6}{\"TOTAL\":>7}{\"%\":>6}')
for name in sorted(p,key=lambda x:-p[x]['total']):
    c=p[name]; pct=round(100*c['done']/c['total']) if c['total'] else 0
    print(f'{name[:37]:38}{c[\"done\"]:6}{c[\"total\"]:7}{pct:5}%')"
}

lin_project_week() {           # completed this week grouped by project (default 7 days)
  local d; d=$(_days_ago "${1:-$LIN_DEFAULT_DAYS}")
  _q --state completed --updated-after "$d" | python3 -c "
import sys,json,collections
c=collections.Counter((i.get('project') or {}).get('name','(none)') or '(none)' for i in json.load(sys.stdin)['nodes'])
print(f'Completed by project since $d:')
[print(f'{v:4d}  {p}') for p,v in c.most_common()]"
}

lin_canceled_audit() {         # what got canceled, by team and assignee
  _q --state canceled | python3 -c "
import sys,json,collections
n=json.load(sys.stdin)['nodes']
bt=collections.Counter((i.get('team') or {}).get('key','?') for i in n)
ba=collections.Counter((i.get('assignee') or {}).get('displayName','(none)') for i in n)
print(f'Canceled issues: {len(n)}')
print(' by team:  '+', '.join(f'{t}={v}' for t,v in bt.most_common()))
print(' by person:'); [print(f'   {v:3d}  {u}') for u,v in ba.most_common(10)]"
}

lin_cycle_progress() {         # active cycle for a team: done vs remaining.  lin_cycle_progress ENG
  local t="${1:-$LIN_DEFAULT_TEAM}"
  [ -z "$t" ] && { echo "usage: lin_cycle_progress <TEAM>  (or set LIN_DEFAULT_TEAM via lin_setup)"; return 1; }
  _require_linear || return 1
  linear issue query --team "$t" --cycle active --all-states --limit 0 --json --no-pager | python3 -c "
import sys,json,collections
n=json.load(sys.stdin)['nodes']
c=collections.Counter((i.get('state') or {}).get('name','') for i in n)
done=sum(v for s,v in c.items() if s in ('Done',))
print(f'$t active cycle: {len(n)} issues, {done} done ({round(100*done/len(n)) if n else 0}%)')
[print(f'  {v:3d}  {s}') for s,v in c.most_common()]"
}

# ---- 5. Leadership dashboards ----------------------------------------------

lin_summary() {                # one-screen workspace dashboard
  _q --all-states | python3 -c "
import sys,json,collections
n=json.load(sys.stdin)['nodes']
st=collections.Counter((i.get('state') or {}).get('name','') for i in n)
tm=collections.Counter((i.get('team') or {}).get('key','?') for i in n)
pr=collections.Counter((i.get('project') or {}).get('name','') for i in n if i.get('project'))
print(f'WORKSPACE SUMMARY — {len(n)} issues')
print(' By status: '+', '.join(f'{s}={v}' for s,v in st.most_common()))
print(' By team:   '+', '.join(f'{t}={v}' for t,v in tm.most_common()))
print(' Top projects:'); [print(f'   {v:4d}  {p}') for p,v in pr.most_common(8)]"
}

lin_throughput() {             # weekly completion trend over the last N days (default 56 = 8 wks)
  local d; d=$(_days_ago "${1:-56}")
  _q --state completed --updated-after "$d" | python3 -c "
import sys,json,collections,datetime
n=json.load(sys.stdin)['nodes']
c=collections.Counter()
for i in n:
    dt=datetime.datetime.fromisoformat(i['updatedAt'].replace('Z','+00:00'))
    y,w,_=dt.isocalendar(); c[f'{y}-W{w:02d}']+=1
print(f'Completions per ISO week since $d:')
for wk in sorted(c): print(f'  {wk}  {c[wk]:3d}  '+'#'*c[wk])"
}

lin_backlog_aging() {          # backlog size per team + oldest item age
  _require_linear || return 1
  linear issue query --all-teams --state backlog --limit 0 --json --no-pager | python3 -c "
import sys,json,collections,datetime
now=datetime.datetime.now(datetime.timezone.utc)
n=json.load(sys.stdin)['nodes']
by=collections.defaultdict(list)
for i in n: by[(i.get('team') or {}).get('key','?')].append(i)
print(f'Backlog: {len(n)} issues')
for t in sorted(by,key=lambda x:-len(by[x])):
    ages=[(now-datetime.datetime.fromisoformat(i['createdAt'].replace('Z','+00:00'))).days for i in by[t]]
    print(f'  {t:5} {len(by[t]):4d} issues, oldest {max(ages)}d')"
}

lin_search() {                 # full-text search across everything:  lin_search "term"
  [ -z "$1" ] && { echo 'usage: lin_search "<term>"'; return 1; }
  _require_linear || return 1
  linear issue query --all-teams --all-states --search "$1" --search-comments --limit 0 --json --no-pager | python3 -c "
import sys,json
n=json.load(sys.stdin)['nodes']
print(f'Matches for \"$1\": {len(n)}')
for i in n[:40]: print(' ',i['identifier'],(i.get('state') or {}).get('name',''),'-',i['title'][:60])"
}

lin_my_week() {                # your week:  lin_my_week [username] [days]
  local u="${1:-$LIN_USERNAME}"
  [ -z "$u" ] && { echo "usage: lin_my_week <username> [days]  (or set LIN_USERNAME via lin_setup)"; return 1; }
  _require_linear || return 1
  local d; d=$(_days_ago "${2:-$LIN_DEFAULT_DAYS}")
  echo "== @$u completed since $d =="
  linear issue query --assignee "$u" --state completed --updated-after "$d" --all-teams --limit 0 --json --no-pager | python3 -c "import sys,json;n=json.load(sys.stdin)['nodes'];print(f'{len(n)} completed');[print(' ',i['identifier'],'-',i['title'][:60]) for i in n]"
  echo "== @$u active now =="
  linear issue query --assignee "$u" --state started --all-teams --limit 0 --json --no-pager | python3 -c "import sys,json;n=json.load(sys.stdin)['nodes'];print(f'{len(n)} in progress');[print(' ',i['identifier'],'-',i['title'][:60]) for i in n]"
}

# ---- 6. Export ---------------------------------------------------------------

lin_digest() {                 # combined weekly digest (flow, leaderboard, teams, risk)
  local n="${1:-$LIN_DEFAULT_DAYS}"
  lin_flow_week "$n"; echo
  lin_leaderboard "$n"; echo
  lin_team_completed_week "$n"; echo
  lin_stale_wip; echo
  lin_priority_risk
}

lin_export() {                 # export any report:  lin_export <md|pdf> <report> [args]
  local fmt="$1"
  case "$fmt" in
    md|pdf) shift ;;
    *) echo "usage: lin_export <md|pdf> <report> [args]     e.g. lin_export pdf leaderboard 30"
       echo "reports: any lin_* command name without the prefix (leaderboard, summary, digest, ...)"
       return 1 ;;
  esac
  local report="${1#lin_}"; shift
  if ! command -v "lin_$report" >/dev/null 2>&1; then
    echo "unknown report '$report' — run lin_help for the list" >&2; return 1
  fi
  local base="linear_${report}$(date +_%F)"
  local md="$base.md" tmpbase=""
  # For PDF the markdown is only an intermediate — build it in a temp file so it
  # never clobbers a real .md export with the same name.
  if [ "$fmt" = "pdf" ]; then
    tmpbase="$(mktemp -t lin_export)" || return 1
    md="$tmpbase.md"
  fi
  {
    echo "# Linear report — ${report//_/ }"
    echo
    echo "*Generated $(date +%F) by linear-insights${1:+ (args: $*)}.*"
    echo
    echo '```'
    "lin_$report" "$@"
    echo '```'
  } > "$md" || { rm -f "$md" "$tmpbase"; return 1; }
  if [ "$fmt" = "pdf" ]; then
    local rc=0
    python3 "$LIN_INSIGHTS_DIR/md2pdf.py" "$md" --out "$base.pdf" || rc=1
    rm -f "$md" "$tmpbase"
    return $rc
  fi
  echo "  -> $md"
}

lin_export_tasks() {           # every issue for a user, full detail, one md:  lin_export_tasks [user] [out.md]
  local u="${1:-$LIN_USERNAME}"
  [ -z "$u" ] && { echo "usage: lin_export_tasks <username> [out.md]  (or set LIN_USERNAME via lin_setup)"; return 1; }
  _require_linear || return 1
  local out="${2:-${u}_tasks.md}"
  local ids
  ids=$(linear issue query --assignee "$u" --all-teams --all-states --limit 0 --json --no-pager \
    | python3 -c "import sys,json; [print(n['identifier']) for n in json.load(sys.stdin)['nodes']]") || return 1
  [ -z "$ids" ] && { echo "no issues found for @$u"; return 1; }
  local total; total=$(printf '%s\n' "$ids" | wc -l | tr -d ' ')
  echo "Exporting $total issues for @$u ..."
  {
    echo "# $u — Linear Task Export"
    echo
    echo "*Every Linear issue assigned to @$u — full descriptions and comments. Generated $(date +%F).*"
  } > "$out"
  local i=0 id
  while read -r id; do
    [ -z "$id" ] && continue
    i=$((i+1))
    printf '\r  %d/%d %s   ' "$i" "$total" "$id"
    printf '\n\n---\n\n' >> "$out"
    linear issue view "$id" --no-pager >> "$out" 2>/dev/null
  done <<EOF
$ids
EOF
  printf '\r'
  echo "  -> $out  ($total issues)"
  echo "Tip: lin_pdf $out"
}

lin_pdf() {                    # markdown -> PDF via md2pdf.py:  lin_pdf report.md
  [ -z "$1" ] && { echo "usage: lin_pdf <file.md> [md2pdf.py options]"; return 1; }
  python3 "$LIN_INSIGHTS_DIR/md2pdf.py" "$@"
}

# ---- help -------------------------------------------------------------------

lin_help() {
  cat <<'EOF'
Linear insights — available commands (most take an optional N = days):
  SETUP      lin_setup                first-time setup (install, auth, defaults)
             lin_auth login           authenticate the linear CLI
             lin_doctor               check install / auth / config health
  ACTIVITY   lin_active_week [N]      who was active in last N days
             lin_completed_week [N]   list completed in last N days
             lin_leaderboard [N]      completion ranking by person
             lin_team_completed_week [N]  completed by team
             lin_created_week [N]     new issues (intake) by team
             lin_flow_week [N]        created vs completed (net)
  WIP/RISK   lin_wip                  everything in progress now
             lin_wip_by_person        WIP load per person (overload)
             lin_stale_wip [N=14]     started but idle N+ days
             lin_unassigned           open work with no owner
             lin_high_priority        open Urgent/High items
             lin_priority_risk        high items unassigned or stale
  PEOPLE     lin_person [user]        one person's snapshot
             lin_idle [N]             people with no activity in N days
  TEAMS      lin_team_scorecard       open/done/canceled per team
             lin_project_rollup       issues per project + % done
             lin_project_week [N]     completed by project this week
             lin_canceled_audit       what got canceled, by whom
             lin_cycle_progress [TEAM]  active cycle done vs remaining
  LEADERSHIP lin_summary              one-screen workspace dashboard
             lin_throughput [N=56]    weekly completion trend
             lin_backlog_aging        backlog size + age per team
             lin_search "<term>"      full-text search everywhere
             lin_my_week [user] [N]   one person's week (completed + active)
  EXPORT     lin_export <md|pdf> <report> [args]   any report above -> file
                                      e.g. lin_export pdf leaderboard 30
             lin_digest [N]           combined weekly digest (pipe or export it)
             lin_export_tasks [user]  all of a user's issues, full detail -> md
             lin_pdf <file.md>        markdown -> clean A4 PDF
EOF
}

if command -v linear >/dev/null 2>&1; then
  echo "linear-insights loaded — run 'lin_help' to see all commands."
else
  echo "linear-insights loaded — run 'lin_setup' to install and configure the Linear CLI."
fi
