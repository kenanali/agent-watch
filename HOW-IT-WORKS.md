# How it works

## The idea

A black-and-white poster of the work agents have pushed to your GitHub: hairline boxes, extra-wide heavy type, and solid blocks standing out of a flat page.

## What each thing on screen means

| On screen | In GitHub |
|---|---|
| Box | One repository. More commits, larger box. Past 36 projects, the smallest share one box |
| Block | One commit on the repository's main branch, in date order from the top left |
| How far a block stands out | Lines added plus lines removed, on a log scale |
| Mark on the block | The model that signed the commit: Opus solid white, Fable half, Sonnet a centre dot, Automatic empty |
| White panel | The latest push |
| Running line | The last nine pushes signed by a model |
| Bars along the bottom | Commits per week for the last 44 weeks: solid for signed work, outlined for automatic |

## The loop

1. **Today** (20 seconds the first time, then 60). The finished page. A slow swell crosses the blocks from corner to corner.
2. **Rewind** (4 seconds). The history runs backwards to nothing.
3. **Replay** (60 seconds). Every commit lands again, slowly at first, with the date and counts running.

A new commit that arrives while the screensaver is up jumps out of its box, its box title turns white, and the white panel says "Just in". If the replay is running, it speeds through to today first, so the block has a place to land. Boxes keep their places through live pushes unless a project is new or its box is full.

With two displays, the second starts on the replay, so the two do not show the same picture.

## Any display

The page is laid out from the screen's proportions, not its pixel count, and lines and type are drawn at the display's own resolution.

| Screen | Layout |
|---|---|
| Upright or square | Header stacked in rows, boxes below |
| Ordinary, such as a laptop | Header split in two |
| Very wide, more than twice as wide as tall | Header split in three |

The boxes always take the room that is left, and are packed again for each shape. The whole page drifts by a few pixels, so no line sits in one spot all night.

## The GitHub connection

It reads the full history once. After that a small background program, Agent Watch Link, stays connected:

1. Every six hours it asks GitHub one question: has any repository changed since last time?
2. When nothing has changed, GitHub returns an empty "304 Not Modified" answer, which does not count against the hourly limit.
3. When a repository has changed, it fetches only the new commits in that repository.
4. It saves the result to a file on this Mac, and the screensaver picks up the change within two seconds.
5. If a check fails, such as when the Mac is offline, it tries again every 15 minutes. A check that falls due while the Mac sleeps runs soon after it wakes.

It signs in with a read-only key kept in the Mac's Keychain, or through the GitHub command-line tool. New repositories join by themselves.

**Why not have GitHub push to the Mac (webhooks)?** GitHub can only push to a public web address. That means a hosted server receiving activity from private repositories. Asking every six hours keeps everything on this Mac. The cost is that new work can take up to six hours to show.

## What counts as agent work

- **Signed:** the commit message carries a "Co-Authored-By: Claude" line, or Claude is the author. The model comes from that line.
- **Automatic and unsigned (empty mark):** scheduled jobs, Dependabot, and commits with no model named.
- **Left out:** forks, and commits by the people whose open-source projects were copied into a repository.
- **Counted once:** a commit that appears in two repositories shows in the first.

## Privacy

Project names show on screen. Commit messages and code never do, and they are never saved. `config.json` can rename or hide any project.

## Inspiration


| Reference | What it does | Taken | Left |
|---|---|---|---|
| [Gource](https://raw.githubusercontent.com/acaudwell/Gource/master/README.md) | A repository as a growing tree, with contributors appearing as they work | Replaying history, and workers you can watch | One repository at a time, flat look |
| [GitHub globe](https://github.blog/engineering/how-we-built-the-github-globe) | Live pull requests as arcs over a globe; longer arcs fly higher | Arc height by distance, and the "proof of life" rule: only real events move | The globe |
| [Git City](https://raw.githubusercontent.com/srizzon/git-city/main/README.md) | Each GitHub user as a building, height from contributions | Height as volume of work | Pixel city. Buildings hide the individual commits |
| [GitHub Planet](https://discourse.threejs.org/t/github-planet-turn-your-github-activity-into-a-living-3d-planet/93235) | GitHub activity as a growing planet | Something that visibly grows | One object for all projects |
| [GitHub Matrix](https://raw.githubusercontent.com/winterbe/github-matrix-screensaver/master/README.md) | A Mac screensaver of recent public commits as falling text | Code characters as material | The green rain |
| [gitlogue](https://github.com/yhirose/gitlogue) | Replays commits as typing in a terminal | The cinematic replay | Real code on screen |

None of the six shows several projects and several agents at once, which is the point of this one.

## How it is built

- Native Swift and Metal, Apple's graphics layer. 
- The graphics card draws the blocks. Words are drawn once at exact size and kept.
- Under 4 milliseconds a frame at 5120 by 2160 and at 3780 by 6720, measured on an M4 Max.
