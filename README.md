# Agent Watch

A Mac screensaver that draws every commit your coding agents push to GitHub. Each project is a box, each commit is a block, and new work lands in front of you.

[![The screensaver running](docs/media/film.gif)](https://kenanali.github.io/agent-watch/)

**[See the full film and try a block yourself](https://kenanali.github.io/agent-watch/)**

The projects in every picture here are made up.

## What you see

| On screen | On GitHub |
|---|---|
| Box | One repository. More commits make a larger box |
| Block | One commit on the main branch, in date order |
| How far a block stands out | Lines added plus lines removed |
| Mark on the block | The Claude model that signed the commit: Opus solid white, Fable cut in half, Sonnet a dot, Automatic empty |
| White panel | The latest push |
| Bars along the bottom | Commits per week for the last 44 weeks |

It shows today's page for a minute, rewinds to your first commit, then lands every commit again over sixty seconds. It looks for new commits every six hours, and they jump out of their boxes when they arrive. To check more or less often, change `every` in [`Schedule.swift`](Sources/SaverCore/Schedule.swift) and install again.

It fits any screen, sideways or upright:

| Ultra-wide | Upright |
|---|---|
| <img src="docs/media/ultrawide.webp" alt="The screensaver on an ultra-wide display" width="620"> | <img src="docs/media/upright.webp" alt="The screensaver on an upright display" width="150"> |

## Look before you sign in

You need macOS 14 or later and Apple's free command-line tools (`xcode-select --install`). This opens a window with made-up projects. It needs no sign-in and installs nothing.

```bash
git clone https://github.com/kenanali/agent-watch.git
cd agent-watch
swift run -c release Preview demo
```

## Install

**1. Sign in.** Choose one.

*A read-only key (safer).* [Make a fine-grained key on GitHub](https://github.com/settings/personal-access-tokens/new). Under **Repository access** choose **All repositories**. Under **Permissions** add **Contents** and leave it on **Read-only**. GitHub adds **Metadata: Read-only** by itself. Then paste the key here:

```bash
scripts/build.sh
build/AgentWatchLink key
```

*The GitHub command-line tool (quicker).* If `gh auth status` says you are signed in, there is nothing to do.

**2. Turn it on.**

```bash
scripts/install.sh
```

Then open System Settings, go to Screen Saver, and choose **Agent Watch**.

## What it does with your GitHub account

**It can only read.** Every request goes through [`ReadOnly.swift`](Sources/SaverCore/ReadOnly.swift), twenty-five lines long, before it leaves your Mac. Anything that isn't a read, or isn't going to `api.github.com`, is refused.

The code also holds a short-code sign-in for a download that isn't out yet. It uses two pages on `github.com`, it can only pass a sign-in back and forth, and it is switched off in this version.

These are all the requests it makes:

| Request | What for | When |
|---|---|---|
| `GET /user/repos` | The list of repositories you own, to see whether any has changed | Every six hours. When nothing has changed, GitHub sends back an empty answer |
| `POST /graphql`, query only | Commits on the main branch: id, date, message, author, lines added and removed | The full history once, then only what's new when a repository changes |
| `GET /user` | Your username, to tell your commits from other people's | Once |

**What it keeps, on your Mac only:** your username, your repository names, when each last changed, and each commit's id, time, model, line counts and whether it is yours. The folder is `~/Library/Application Support/Agent Watch`, and only your user account can open it.

**What it throws away:** commit messages and author details pass through memory, to find the line that names the model and to tell whose commit it is. They are never saved or shown.

**What it never does:** download your code, write to GitHub, or send anything anywhere else. There is no server and there are no analytics or other code libraries. It never asks for your Mac password.

**The difference between the two sign-ins.** With a read-only key, GitHub itself blocks any change, whatever this program does. The `gh` sign-in can usually change things on GitHub, so with that choice you rely on the check in this program and not on GitHub.

### Check it yourself

```bash
grep -rn "://" Sources     # every web address in the code
swift test                 # tests fail if it gains another address or a way to write (needs Xcode)
open ~/Library/Application\ Support/Agent\ Watch     # everything it has saved
```

What it installs, all inside your own user folder:

- the screensaver, in `~/Library/Screen Savers`
- the background program, Agent Watch Link, and its saved data, in the folder above
- a login item that starts Agent Watch Link: `~/Library/LaunchAgents/ai.littlelegion.agent-watch.link.plist`

## Hide or rename a project

Project names show on your screen. Edit `config.json` in the saved folder, and the screen follows within two seconds.

```json
{
  "rename": { "real-repo-name": "Name to show" },
  "hide": ["another-repo-name"]
}
```

## Remove it

```bash
scripts/uninstall.sh
```

This stops Agent Watch Link and deletes the screensaver, everything it saved, and the key in your Keychain. If you made a key, delete it on GitHub too.

## What it can't do yet

- It shows repositories your account owns, not an organisation's.
- It names Claude models only, from the `Co-Authored-By: Claude` line. Commits by other agents show as Automatic.
- The read-only key is new and hasn't been tried with a real account yet. If it doesn't work for you, please open an issue.

More on the layout, the replay and the choices behind them: [HOW-IT-WORKS.md](HOW-IT-WORKS.md).

## Credits

Made by [Little Legion](https://littlelegion.ai). The page is set in [Archivo](https://github.com/Omnibus-Type/Archivo), under the [SIL Open Font License](docs/font/OFL.txt).

Agent Watch is not made by or affiliated with GitHub. GitHub is a trademark of GitHub, Inc.

Free to use, change and share under the [MIT licence](LICENSE). The Little Legion name and logo are not part of that licence.
