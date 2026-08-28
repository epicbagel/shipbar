# Shipbar

Watch the projects you actually care about from the [Omarchy](https://omarchy.org)
bar: when each repo was last pushed, and what [Vercel](https://vercel.com) and
[Heroku](https://heroku.com) then did with it.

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
shipbar list                # what is currently watched
shipbar open kith vercel    # github (default), vercel, or heroku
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

Refreshing costs one batched GitHub GraphQL query for every watched repo at
once, plus one call per linked Vercel and Heroku project, all issued in
parallel. That is why the default poll is three minutes rather than seconds,
and why there is a separate, faster interval used only while something is
actually building.

Tokens are read from the Vercel CLI's `auth.json` and, because the Heroku CLI
keeps its own in the system keyring, from `heroku auth:token`. Neither is
printed or logged, and both reach `curl` through stdin as config rather than on
a command line, where any local process could read them out of `/proc`.

## License

MIT
