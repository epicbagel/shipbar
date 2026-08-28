# Shipbar

Watch the projects you actually care about from the [Omarchy](https://omarchy.org)
bar: when each repo was last pushed, and what [Vercel](https://vercel.com) and
[Heroku](https://heroku.com) then did with it.

![Shipbar](preview.png)

## Why

A project directory is a poor status board. `git log` tells you what you did
locally, the GitHub page tells you what arrived, and the deploy dashboards tell
you whether it built — and none of them tell you the thing you actually want to
know, which is whether the work you finished this morning is live.

Shipbar puts those three on one line per project. It stays quiet while
everything is fine: healthy means the icon plus how long it has been since
anything shipped. It goes red when a build has failed, which is the case worth
interrupting you for.

## Requirements

```bash
omarchy pkg add curl jq git github-cli
```

Plus a login for whichever hosts you use — Shipbar reads the tokens from the
CLIs you have already authenticated, so there is nothing to paste anywhere:

```bash
gh auth login          # GitHub, for push times
vercel login           # optional
heroku login           # optional
```

## Install

```bash
omarchy plugin add https://github.com/epicbagel/shipbar.git --enable
omarchy-restart-shell
```

The restart matters: `omarchy plugin update` reloads a plugin's service but
does not re-instantiate its bar widget.

## What it watches

On first run Shipbar scans your project directory and seeds a watchlist with
every repo that has a deployment link — a `.vercel/project.json` written by
`vercel link`, or a `git.heroku.com` remote. Everything else is ignored, which
is the point: a directory of a hundred repos is not a hundred things you want
on your bar.

The list is yours to edit afterwards, one directory name per line:

```bash
$EDITOR ~/.config/shipbar/projects
```

Any repo can go in it, deployment link or not; one without a link simply shows
its push time.

## Hiding projects

A directory of eighty repos is not eighty things you want polled every few
minutes. Hover a project in the panel and click the `×` to archive it: it stays
in the watchlist and keeps its push time, but stops costing a call to Vercel and
Heroku. The `Archived (n)` button switches to that list, where `↺` restores one.

![Archived projects](preview-archived.png)

```bash
shipbar archive marketing-site prototype
shipbar unarchive prototype
shipbar archived
```

Archived projects are deliberately not polled, so a build that fails in one will
not colour the bar or raise a notification. That is the trade being made: fewer
projects asked about, less to pay for asking.

## Configuration

`~/.config/shipbar/config` is sourced as bash and is optional:

```bash
ROOT="$HOME/Dev/GitHub"   # where your projects live
TIMEOUT=20                # seconds per API call
STALE_DAYS=30             # reserved for future use
```

Poll intervals, the bar label, and notifications are widget settings, set in
the bar's own configuration rather than here.

## Use

Left click opens the panel, middle click forces a refresh. In the panel, a
click on any project opens its GitHub repo.

The panel can also be opened from a keybinding, which is what the IPC target is
for:

```bash
omarchy-cmd-shell ipc call shipbar-panel toggle
```

```bash
shipbar status              # one JSON object, everything below is derived from it
shipbar discover            # repos with a deploy link, and what they point at
shipbar discover --write    # seed ~/.config/shipbar/projects
shipbar list                # what is watched, and which are archived
shipbar archive <project>   # stop polling it, keep it listed
shipbar unarchive <project> # start polling it again
shipbar archived            # just the archived names
shipbar open storefront vercel  # github (default), vercel, or heroku
shipbar doctor
```

## Removing it

```bash
omarchy plugin remove io.github.epicbagel.shipbar
omarchy-restart-shell
rm -rf ~/.config/shipbar
```

## Notes

Project states, most alarming first: `failed` (a Vercel deployment errored or
was canceled, or a Heroku build failed), `building` (anything queued,
initializing, building, or pending), `unpushed` (commits sitting on your
machine that the remote has not seen), and `ok`.

Uncommitted changes are shown on a project's row but deliberately do not colour
the bar. An uncommitted working tree is what working looks like; commits you
finished and never pushed are the ones nobody else has.

A Heroku remote can outlive the app it points at. Rather than rendering that
identically to "this project has no Heroku", a linked app the API cannot find
is reported as `missing`, so a stale remote is visible instead of silent.

Refreshing costs GitHub queries for every watched repo, plus one call per linked
Vercel and Heroku project, all issued in parallel up to `PARALLEL` at a time.
That is why the default poll is three minutes rather than seconds, and why there
is a separate, faster interval used only while something is actually building.

GitHub resolves aliases within one GraphQL query in series, so a single query
covering seventy repositories took 5.4s while three concurrent queries of
twenty-four each took 1.5s for the same seventy. Repositories are therefore
fanned out in chunks of `GH_CHUNK` rather than sent as one large request. On
this machine eighty watched projects refresh in about 5.7s, and nine in about
3.4s.

`gh` exits non-zero when any single repository in a query cannot be resolved —
renamed, deleted, or invisible to the token — even though every other alias in
the same response came back fine. Its exit code is therefore ignored and the
body parsed: those repositories are reported as `not found` on their own row
instead of costing every other project its status.

Tokens are read from the Vercel CLI's `auth.json` and, because the Heroku CLI
keeps its own in the system keyring, from `heroku auth:token`. Neither is
printed or logged, and both reach `curl` through stdin as config rather than on
a command line, where any local process could read them out of `/proc`.

## License

MIT
