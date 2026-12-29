<div align="center">

<img src=".github/banner.svg" alt="Linear Insights: manager reports from your terminal" width="100%">

<h3>25+ ready-to-run Linear reports for product managers, GMs and CTOs, each a single shell command.</h3>

<p>
  <a href="#quick-start">Quick start</a> ·
  <a href="#commands">Commands</a> ·
  <a href="#exporting-reports">Export</a> ·
  <a href="#troubleshooting">Troubleshooting</a>
</p>

<p>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-5E6AD2?style=flat-square" alt="license: MIT"></a>
  <img src="https://img.shields.io/badge/shell-bash_or_zsh-4EAA25?style=flat-square" alt="shell: bash or zsh">
  <img src="https://img.shields.io/badge/python-3-3776AB?style=flat-square" alt="python: 3">
  <img src="https://img.shields.io/badge/platform-macOS_%7C_Linux-111827?style=flat-square" alt="platform: macOS | Linux">
</p>

</div>

---

Linear's UI is great for working issues; it is not great at answering manager questions like "who shipped what this week?", "which high-priority items are stuck?", or "is the backlog growing faster than we close it?". This toolkit answers those in one command each, straight from your terminal.

```
$ lin_leaderboard
Completion leaderboard since 2026-07-05:
 1.   35  johndoe
 2.   15  janedoe
 3.   13  alexsmith

$ lin_flow_week
Since 2026-07-05:  created=149  completed=129  net=20
```

Built on the excellent [`schpet/linear-cli`](https://github.com/schpet/linear-cli) plus a bit of `python3` aggregation. No servers, no API glue code, no dependencies beyond those two.


## Quick start

```bash
git clone https://github.com/Amh-42/linear-insights.git
cd linear-insights
source linear-insights.sh
lin_setup        # installs the linear CLI, logs you in, asks for your defaults
lin_help         # list every command
lin_summary      # your first report
```

`lin_setup` walks you through everything interactively:

1. **Install**: installs `schpet/tap/linear` via Homebrew if missing.
2. **Authenticate**: runs `lin_auth login`. You paste a personal API key from
   [linear.app/settings/account/security](https://linear.app/settings/account/security)
   (you must be a workspace member; guests can't create keys).
3. **Your defaults**: asks for your default team key, your Linear username,
   the default report window, and the PDF brand line, and saves them to
   `~/.config/linear-insights/config`.
4. **Linear CLI config**: offers to write `~/.config/linear/linear.toml`
   (`team_id` + `issue_sort`), which the CLI itself needs to avoid
   "Could not determine team key" / "Sort must be provided" errors.

To have the toolkit in every shell, add to your `~/.zshrc` or `~/.bashrc`:

```bash
source /path/to/linear-insights/linear-insights.sh
```

Run `lin_doctor` anytime to verify the install, auth, and config are healthy.

## Requirements

- The [`schpet/linear-cli`](https://github.com/schpet/linear-cli) (`lin_setup` installs it, or `brew install schpet/tap/linear`)
- `python3` (built in on macOS; any Linux distro package works)
- bash or zsh; macOS and Linux are both supported
- For PDF export only: Google Chrome or Chromium

## Configuration

`lin_setup` writes `~/.config/linear-insights/config`. Every value can also be
set as an environment variable (env wins over the file):

| Variable | What it does | Default |
|---|---|---|
| `LIN_DEFAULT_TEAM` | Team key used by `lin_cycle_progress` when no arg given | none |
| `LIN_USERNAME` | Default user for `lin_person` / `lin_my_week` | none |
| `LIN_DEFAULT_DAYS` | Default window (days) for the weekly reports | `7` |
| `LIN_PDF_BRAND` | Brand line on PDF covers from `lin_pdf` / `md2pdf.py` | `Linear Insights` |
| `LINEAR_API_KEY` | Used by the linear CLI itself; alternative to `lin_auth login` (handy in CI) | none |
| `CHROME_PATH` | Explicit Chrome/Chromium binary for PDF export | auto-detected |

## Commands

Most take an optional `N` = number of days (default 7). Full explanations with
example output are in **[docs/SMART_QUERIES.md](docs/SMART_QUERIES.md)**.

| Command | Report |
|---|---|
| `lin_setup` | First-time setup (install, auth, defaults) |
| `lin_auth login` | Authenticate the linear CLI |
| `lin_doctor` | Check install / auth / config health |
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
| `lin_digest [N]` | Combined weekly digest (flow, leaderboard, teams, risk) |
| `lin_export <md\|pdf> <report> [args]` | Export **any** report above to a file |
| `lin_export_tasks [user]` | All of a user's issues, full detail → Markdown |
| `lin_pdf <file.md>` | Markdown → clean A4 PDF |

## Exporting reports

Every report can be exported to Markdown or PDF with one command. No flags to
remember per report. `lin_export` wraps them all:

```bash
lin_export md leaderboard          # -> linear_leaderboard_2026-07-12.md
lin_export pdf leaderboard 30      # last 30 days, straight to PDF
lin_export pdf summary             # workspace dashboard as a PDF
lin_export pdf digest              # the whole weekly digest, ready to share
```

Report args pass straight through (`lin_export pdf leaderboard 30` ≡
`lin_leaderboard 30`). For PDF, the intermediate Markdown is a temp file and is
deleted once the PDF is ready. `lin_digest` on its own prints the combined
weekly read (flow, leaderboard, team rollup, stale WIP, priority risk) to the
terminal, which is handy for pasting into Slack.

## Exporting issues to documents

```bash
lin_export_tasks               # every issue assigned to $LIN_USERNAME -> <user>_tasks.md
lin_export_tasks alice         # someone else
lin_pdf alice_tasks.md         # optional PDF
```

For the full-workspace version (one document per person with summaries and
indexes), see **[docs/EXPORT_GUIDE.md](docs/EXPORT_GUIDE.md)**.

## Markdown → PDF

`md2pdf.py` turns any Markdown file into a clean A4 PDF with a cover page.
No Python packages needed, just headless Chrome. The intermediate HTML is
created in a temp file and deleted automatically once the PDF is ready.

```bash
lin_pdf weekly_digest.md                    # via the toolkit
python3 md2pdf.py report.md                 # or directly
python3 md2pdf.py report.md --title "Q3 Review" --sub "Engineering" --brand "My Team"
python3 md2pdf.py report.md --out ~/Desktop/report.pdf
```

The cover title comes from the first `# ` heading, an italic line under it
becomes the subtitle, and `Author:` / `Status:` / `Date:`-style lines near the
top become cover metadata.

## A note on dates and "this week"

- "This week" means the last N days (default 7), computed portably on both
  BSD (macOS) and GNU (Linux) `date`.
- Linear's CLI filters by `--created-after` and `--updated-after`. There is no
  "completed-after" filter, so **"completed this week"** = issues currently in
  a completed state that were **updated** in the window. Completing an issue
  updates it, so this is an accurate proxy. An old Done issue re-touched
  this week can slip in. Treat completion counts as "very close", not audited
  to the minute.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Sort must be provided…` | Set `issue_sort = "priority"` in `~/.config/linear/linear.toml` (lin_setup offers this), or add `--sort priority`. |
| `Could not determine team key…` | Set `team_id` in that config file, or add `--team KEY`. |
| `linear: command not found` | Run `lin_setup`, or `brew install schpet/tap/linear`. |
| Login fails / 401 | Recreate the API key and run `lin_auth login` again. |
| Rate-limit errors on big exports | Lower parallelism (see EXPORT_GUIDE). |
| `Chrome/Chromium not found` from md2pdf | Install Chrome, or `export CHROME_PATH=/path/to/chromium`. |

## License

[MIT](LICENSE) © Anwar Misbah

<div align="center"><br><sub>Ask · Run · Report</sub></div>
