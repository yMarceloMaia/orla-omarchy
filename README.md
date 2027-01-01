# Orla

![Orla settings with the Segments layout selected and the running dock along the bottom of the screen](preview.png)

Orla shows the apps on **each monitor’s active workspace**. Pin the apps you
always want nearby, hover to preview windows, and restore minimized windows
without leaving the dock.

[Install](#install) · [Layouts](#layouts) · [Widgets](#widgets) · [Privacy](#privacy-and-permissions) · [Update](#update) · [Remove](#remove)

## What’s new in 1.3.0

- **[Segments](#segments)** is a new layout: islands you can split, join and place
  anywhere along the edge. **[Slim](#slim)** can take the place of the system bar.
- **[Each monitor](#one-dock-per-monitor)** can have a layout, size and widgets of its own.
- **[Profiles and backups](#profiles-and-backups)** save how the dock is set up.
- **Unread notifications** are counted on each app's icon.
- **Pin by dragging**, scroll over an app to go through its windows, and open apps
  [by number from the keyboard](#keyboard-shortcuts).
- **Portuguese** joins English. Choose it under **Appearance → Language**, or let Orla
  follow Omarchy's.
- **[HTTP Client](#http-client)** is a new widget, and
  **[your own widgets](PLUGINS.md)** can live outside the plugin.
- **Status Center** can put chosen Omarchy widgets on the dock in every layout.
- New **settings**, panels that can follow the dock's glass, the **top** edge, a
  year view in the calendar and three more **minimize effects**, Genie included.
- **Trash** is a new widget: drop files on it, restore them or empty it.
- **[Drag anything on the dock](#arranging-the-dock)** to any place in every layout,
  and take the icons from [24 to 68 px](#size). Widgets adapt to small sizes.
- **Raised 3D** has a new finish: matte tiles with a thin rim that catches the light.

## What’s new in 1.2.0

- **[GitHub Activity](#github-activity)** brings notifications, assigned issues,
  PR reviews and workflow runs into the dock. Right-click a PR to inspect
  unresolved conversations. Select a month in Activity to explore its totals.
- **[ClickUp](#clickup)** separates assigned tasks from recently updated
  tasks you follow. Expand a task for comments and checklist progress.
- **Notes** groups entries under clearer date headings with note counts.
- **Raised 3D** uses the theme palette for icon and widget backgrounds.
  **Slim** reflects GitHub priorities and overdue ClickUp tasks.

## What’s new in 1.1.2

- Docker Manager offers **Open LazyDocker** when Docker denies access.
- Updated widget and service entry points get fresh QML URLs so the shell
  can load changes without reusing an older interface.

## What’s new in 1.1.1

Docker Manager now uses only the Docker access available to your desktop
session. The privileged installer and password unlock have been removed.

## What’s new in 1.1.0

- **Desktop preferences** stay intact on startup. Choose whether to hide
  the built-in dock or replace the top bar with Status Center.
- **Notch, Omarchy and Slim** join the original three layouts. Slim tracks
  the system bar size and shows widget activity, counts and alerts.
- **Quick Notes, ClickUp and Status Center** bring notes, assigned tasks
  and desktop controls into the dock.
- **Window and PR indicators** tell open windows (a filled mark) from minimized
  ones (a hollow mark and a dimmed icon), and point out pull requests with
  comments to check. The overview also supports keyboard navigation.
- **System Monitor** can use a native Rust sampler. Existing installations
  continue to work with Python.

## Install

Orla runs inside the Omarchy shell as a service plugin. Use an Omarchy
graphical session with Hyprland, Quickshell, Git and Python 3.11 or newer.
The plugin was checked on Omarchy 4.6.1. File drops and recent documents
use PyGObject and GIO. Folder selection and confirmation dialogs use Zenity.

If you use the [standalone edition](https://github.com/yMarceloMaia/Orla),
disable it first. The two editions share preferences. This plugin needs
neither the standalone installer nor a separate systemd service.

Run as your regular user. Orla registers Hyprland layer rules for its
windows and leaves the built-in dock as configured.

```bash
omarchy plugin add https://github.com/yMarceloMaia/orla-omarchy.git --enable
```

If both docks appear and you want to use only Orla, run
`omarchy plugin disable omarchy.dock`. To bring the built-in dock back,
run `omarchy plugin enable omarchy.dock`.

Move the pointer to the bottom edge of your screen. Open the settings icon
at the end of the dock and choose **Dock settings…**. You can also open
settings directly.

```bash
omarchy-shell orla-settings open
```

The examples below use `$ORLA` for the bundled command. Set it once in
each terminal where you use these examples.

```bash
ORLA="$HOME/.config/omarchy/plugins/marcelomaia.orla/orla"
```

## Layouts

Open **Dock settings → Layout**. The preview stays in view and shows your changes.
All seven layouts work on the left, top, bottom and right edges. At the top, the dock
sits below the system bar while that is visible.

### Bar

A floating background wraps the icons. Adjust the corners or extend it across the edge.

![Orla running in the Bar layout](docs/layouts/bar.png)

### Islands

Icons sit directly on the wallpaper, with individual controls for widgets.

![Orla running in the Islands layout](docs/layouts/islands.png)

### Segments

The dock splits into islands. It starts with one for the apps, one for the widgets
and one for the options, together in the center.

- Drag an island by its rim to place it anywhere along the edge. It stays there, at
  the same relative spot on every monitor.
- Drag an item into another island, or to an empty spot for an island of its own. The
  first icon moves the apps together.
- To split or join at an exact point, right-click the options icon and choose
  **Arrange islands**. Reset them under **Layout → Islands**.

All finishes, corner rounding and **Depth effect** apply. Widgets drop their own
background until you hover over or open them. **Raised 3D** keeps it.

![Orla running in the Segments layout](docs/layouts/segments.png)

### 3D Shelf

A perspective shelf sits underneath the icons. Enable **Depth effect** for a raised front edge.

![Orla running in the 3D Shelf layout](docs/layouts/shelf.png)

### Notch

Curved ends join the dock to a thin strip along the screen edge.

![Orla running in the Notch layout](docs/layouts/notch.png)

### Omarchy

A full-width or full-height strip uses the system bar’s colors and launcher symbol.

![Orla running in the Omarchy layout](docs/layouts/omarchy.png)

### Slim

Matches the system bar’s thickness, with a 22 px minimum. Monochrome widget icons open full panels.

Slim can take the place of the system bar. Enable **Clock & Calendar** for the
bar's own clock, in the format set there. Enable **Status Center** to have
Omarchy's widgets directly on the dock, in the bar's order and opening from it.
Its options also hide the system bar.

Slim starts out arranged like that bar: apps and workspaces to the left, the clock in
the middle and the rest to the right. Drag anything to another place, and the first
icon to move the apps together. **Layout → Arrangement** resets it or gathers
everything in the center.

![Orla running in the Slim layout](docs/layouts/slim.png)

### Arranging the dock

In every layout, drag a widget or the options icon to any place, before or after the
apps. The **Applications** icon moves the apps together. **Omarchy**, and **Bar** or **3D Shelf** with
**Fill screen edge**, also take them to either end of the edge. **Layout → Arrangement**
goes back to the usual order.

### Size

**Layout → Size** takes the icons from 24 to 68 px. Lower **Thickness** for a dock
about as thin as its icons.

### Appearance options

**Bar**, **Segments**, **3D Shelf** and **Notch** support Classic, Glass, Paper and Neon.
For Glass, adjust **Transparency** under **Appearance**. Turn off **Panels follow
the dock's glass** to set **Panel transparency** separately, from solid (0%) up. Background blur depends
on the compositor. Bar and 3D Shelf also support **Fill screen edge**.

In **Slim**, choose **Line**, **Dot** or **Pill** under **Window indicator**.
The mark faces the workspace. Its color identifies the focused app.
An open widget uses the theme accent. A short line shows ongoing activity,
such as VPN connectivity or media playback. Closing a panel clears its
highlight. Counts and alerts can remain until the underlying state changes.

### One dock per monitor

With two or more monitors, the settings have a selector in the top corner. Choose a
monitor to give its dock a layout, place, size, finish, transparency, corners, hiding
and widgets of its own. What you leave alone keeps following **All monitors**. The
arrow beside the selector makes that monitor the same as the others again. Pinned
apps, folders, colors and each widget's options are the same everywhere.

## Using the dock

| Action | Result |
| --- | --- |
| Click an app | Launch or focus it. Click its only focused window again to minimize it. With several windows, restore a minimized one first, then cycle through visible windows. |
| Hover over an app with several windows or a minimized one | Preview the windows. Click a preview to focus or restore it. |
| Right-click an app | Pin or unpin it, manage individual windows or open recent documents in supported apps. |
| Middle-click an app | Request a new window. Single-instance apps may reuse a window. |
| Drag an app | Reorder it among the apps. |
| Drag a widget, the options icon or the Applications icon | [Place it anywhere on the dock](#arranging-the-dock). The Applications icon brings the apps along. Use the top grip to move File Tray. |
| Drag an open app among the pinned ones | Pin it there. |
| Drag a pinned app away from the dock | Unpin it. |
| Drop an app's `.desktop` file on the dock | Pin it. |
| Scroll over an app | Go through its open windows. |
| Drop files onto an app | Open them if the app accepts the file types. An outline indicates support. |
| Drag the divider away from the screen edge | Enlarge the icons. Drag toward the edge to shrink them. Slim follows the system bar size instead. |

An app's icon counts the notifications that arrived since you last had it in focus.
Those you dismissed or opened do not count. A web app gets the ones from its own site.
Orla reads them from Omarchy's notification service. Turn it off under **Behavior →
Unread notifications**.

Use **Behavior** to control auto-hide, animations, recently closed apps and
minimized windows. **Minimize effect** there offers **Swoop**, **Genie**, **Tilt** and
**Fade** for windows on their way to the dock and back. **Folders** adds quick-access stacks. On narrow displays, Orla
compacts widgets and places overflow items under **+N**. A fullscreen window
hides the dock on its monitor.

### Window overview

Run `"$ORLA" overview` to see windows on the focused monitor. Use **↑ / ↓**
to change workspace, **← / →** to choose a window, **Enter** to focus or
restore it, and **Esc** to close the overview.

To assign a free shortcut, add a binding to `~/.config/hypr/bindings.lua`.

```lua
o.rebind("SUPER + ALT + D", "Orla window overview", "~/.config/omarchy/plugins/marcelomaia.orla/orla overview")
```

### Keyboard shortcuts

`"$ORLA" app 1` does what a click on the first app of the dock does, on the focused
monitor: open it, focus it, go to its next window or minimize it. Use any free keys.

```lua
for n = 1, 9 do
  o.bind("SUPER + CTRL + ALT + " .. n, "Dock app " .. n, "~/.config/omarchy/plugins/marcelomaia.orla/orla app " .. n)
end
```

### Profiles and backups

**Profiles** saves the whole setup under a name, such as “Work” or “Home”, and goes
back to it in one click. The one that matches the dock says **In use**. From a terminal
or a shortcut, run `"$ORLA" profile use Work`. `"$ORLA" profiles` lists them.

**Save to a file** writes a `.zip` with the settings, the profiles and your local
widgets. Notes, reminders, tokens and VPN profiles stay out of it. **Restore from a
file** checks the file, asks first and replaces the current setup. `"$ORLA" export FILE`
and `"$ORLA" import FILE` do the same. Local widgets are programs, so only restore a
backup you trust. The setup from before is in `settings.previous.json`, and replaced
profiles and widgets are in `replaced/`, all under `~/.config/orla/`.

### Recovering windows

Orla keeps minimized windows open in a special workspace. Use **Behavior →
Lost a window? → Restore all** or run `"$ORLA" recover`. For manual access,
`"$ORLA" rescue` toggles that workspace.

## Widgets

Open **Dock settings → Widgets**. A fresh installation enables **File Tray**
and **Media Player**. The other thirteen widgets are optional.
To add your own, choose **Open folder** at the end of that list and put the
widget's folder there. See the [widget API](PLUGINS.md).

| Widget | What it does |
| --- | --- |
| Trash | Drop local files or folders to move them to the system Trash. Click to restore individual items or right-click to confirm emptying the Trash. Requires GIO and GVfs. |
| File Tray | Drop local files here, then drag them to another app. Removing a reference leaves the file intact. The tray clears on reload. |
| Media Player | Control an MPRIS player. Right-click to switch to icon mode, then hover or click to reveal controls. |
| Clock & Calendar | Show local time and browse months, or the whole year with **Year**. Select a month there to open it. **← / →** move by month or year. |
| Quick Notes | Write and pin notes. Deleted notes remain recoverable for 30 days. |
| Reminders | Track tasks and receive timed desktop alerts through `notify-send` while the widget is running. |
| [Status Center](#status-center) | Open compatible Omarchy bar controls in a panel. Bind `omarchy-shell orla-status toggle` to a shortcut if desired. |
| System Monitor | Inspect CPU, RAM, swap and available temperature sensors. Python works out of the box. [Rust is optional](#optional-rust-sampler). |
| [GitHub Activity](#github-activity) | Track contributions, unread notifications, reviews, PRs and assigned issues. |
| [ClickUp](#clickup) | Browse assigned open tasks and subtasks, search them or open the workspace inbox. |
| [Claude and Codex Usage](#claude-and-codex-usage) | Check usage limits for locally signed-in CLI accounts. |
| [Docker Manager](#docker-manager) | Inspect containers, Compose groups, resource use, ports, logs and health checks. |
| [HTTP Client](#http-client) | Send HTTP, GraphQL, WebSocket and SSE requests, organized in workspaces, environments and collections. Right-click to switch to icon mode. |
| [VPN Manager](#vpn-manager) | Connect to OpenVPN 3 profiles and inspect connection status. |
| [Project Commands](projects/README.md) | Run trusted project commands, follow logs and inspect ports. |
| [Project Resources](projects/README.md) | Track processes, CPU, memory and disk activity by project. |

### Status Center

Each card is a live widget from Omarchy's bar, with its current state under the
name when the widget reports one. Click a card to use it, and right-click for the
widget's own secondary action, as on the bar. The scroll wheel acts on the icon.

- **Quick toggles** has a card for each of the bar's hover-only icons: screen recording, reminders,
  night light, do not disturb and stay awake. Each says whether it is on.
- Type to search by name, state or description. **Enter** opens the first result.
- Arrow keys move between cards, **Enter** presses and **Shift+Enter** right-clicks.
- The star on a card pins it to the top. Use the pencil to pin and hide widgets.
  Hidden widgets do not run in this panel.
- The dock button beside a widget's name, behind the pencil, puts it on the dock next to Status Center.
  Chosen widgets only take room the dock has to spare, and the last chosen give way first.
- Widgets with nothing to show, such as an unplugged device, stay out until they do.

### GitHub Activity

Install GitHub CLI and run `gh auth login --hostname github.com`.

Use the search box to filter loaded items by repository, title, branch,
label or notification reason. Select a row to visit GitHub or **…** to
see the actions for that item. Right-click a pull request to open the same
panel without acknowledging its comments.

- **Inbox** shows up to 100 unread notifications before organization
  filtering. **Mark read** and **Done** change the selected GitHub thread.
  Disable Inbox in widget settings to skip the notification request.
- **Reviews** shows up to 20 open PRs awaiting your review.
- **My PRs** shows your open PRs with review decisions, drafts, conflicts,
  checks and change size. Choose **Priority** (default) or **Newest first**
  by creation date in the footer. Orla remembers the choice per account.
  **New PR** opens a separate list of recently
  pushed branches without a pull request. Open **…** for branch and URL copying, branch
  workflows and previews of unresolved discussions in the first 50 threads.
  Filter multiple conversations by file, author or preview text, or hide
  outdated threads. Select a preview to open the conversation on GitHub.
- **Hidden** stores PR links locally for your GitHub account. Select the
  crossed-out eye in **My PRs** or **Reviews** to hide a PR and mute its
  PR alerts. Inbox notifications stay separate. Select the eye in **Hidden**
  to restore it. PRs outside the current lists remain available as saved links.
- **Issues** shows up to 25 open issues assigned to you. Choose **New issue**
  and select a repository or enter `owner/repository`. Use **…** to comment
  on or close an assigned issue.

The badge shows the count for the highest priority group. PR failures,
conflicts or requested changes come first, followed by comments, review
requests, unread notifications and push suggestions. A PR contributes at
most once to the displayed count. Turn off priority in widget settings to
focus on comments and unread notifications. Desktop alerts for failed checks,
review requests and mentions are opt-in.

Opening a highlighted PR in **My PRs** acknowledges its comment count locally.
A change to a positive count brings the highlight back. The first check includes
existing comments, including your own. Reading a PR elsewhere leaves the local
acknowledgment unchanged.

#### Repositories, workflows and activity

- **Repos** lists favorites and repositories from the loaded tabs. Pin a
  repository with the star, or enter `owner/repository` and choose **Open**.
  Details include stars, forks, open issues and PRs combined, last push,
  the latest stable release among five recent releases and a separate
  **Traffic** view with views and clones over 14 days when permitted.
- **Actions** loads up to 20 runs. Choose **Jobs** to see up to 100 jobs and
  open logs on GitHub. Rerunning failed jobs, cancelling a run, marking a
  notification done and closing an issue require confirmation. Creating
  issues, posting comments and marking a notification read take effect
  when you click their respective buttons. The active account must have
  the necessary permissions.
- **Local** reads registered Git projects and Orla's checkout on demand.
  It shows locally changed entries, branch, upstream differences and
  matching open PRs you authored. Counts use local tracking refs. Orla
  never fetches or changes your branches. **Compare** opens GitHub.
- **Activity** summarizes the current year in UTC with daily and monthly
  totals, streaks, active days, busiest day, monthly chart and counts by
  contribution type. Select a monthly bar to filter the type breakdown and see active days and
  the peak date. **Full year** restores year-to-date counts. Restricted
  contributions have no type breakdown from GitHub.
  Weekly comparisons start on January 14.

Repository details, traffic and workflows are cached in memory for up to
60 seconds per account and organization filter. Local status uses 15 seconds.
Use the refresh icon inside a detail view to bypass that cache.

Orla checks the local Git history of registered projects and its own checkout
for recent pushes. **Compare & create** opens GitHub’s comparison form. Pending comments
take priority over push suggestions.

To exclude an organization from PRs, issues, notifications and the contribution
calendar, run `"$ORLA" set githubExcludedOrg '"example-org"'`, then click
**Refresh**. Clear it with `"$ORLA" set githubExcludedOrg '""'`.

### ClickUp

Group tasks by due date, priority or status. The second tab shows open tasks
you created or watch that changed in the last 14 days and are assigned
elsewhere or unassigned. Expand a task to see recent comments. Time in the
current status requires the ClickUp **Total time in Status** ClickApp.

Create a personal token in ClickUp. Run the setup command in a terminal,
enter the numeric workspace ID from the ClickUp URL and paste the token at
the hidden prompt. Enable the widget or refresh it after setup.

```bash
python3 "$HOME/.config/omarchy/plugins/marcelomaia.orla/plugins/clickup/clickup.py" setup
```

The widget queries ClickUp when enabled, on panel open and on refresh.
Run setup again to change the workspace or token.
[Instruções em português](plugins/clickup/README.md).

### Claude and Codex Usage

Sign in with `claude auth login` or `codex login`. Orla uses the local Claude
OAuth credential to query Anthropic’s usage API. For Codex it requests
`account/rateLimits/read` through the local `codex app-server`.

For an additional Claude profile, use a separate directory and refresh the panel.

```bash
CLAUDE_CONFIG_DIR="$HOME/.claude-work" claude auth login
"$ORLA" set extraClaudeProfile '{"name":"Work","directory":"~/.claude-work"}'
```

Run `"$ORLA" set extraClaudeProfile null` to remove the profile from Orla.
The CLI remains signed in.

### Docker Manager

The widget uses the Docker CLI and the context available to the Omarchy shell.
Containers are grouped by Compose project. Open a container for controls,
health checks and published ports. Shells and live logs use `xdg-terminal-exec`.
Interactive shells require `sh` in the container.

Run `docker ps` as your desktop user to check access. If access is denied,
**Open LazyDocker** opens a separate terminal using Omarchy’s
`omarchy-launch-docker-tui` and `lazydocker`. Omarchy may ask for system
authentication. This grants no additional access to the widget.

To see containers directly in Orla, select a Docker context your user can already access, then click **Refresh**.
A rootless Docker context is one option. Orla never changes socket permissions
or group membership.

### HTTP Client

Type a URL in the compact panel and press **Enter**, or paste a cURL command.
**Ctrl+Shift+E** switches to the expanded mode with collections, history,
tabs and a resizable response. To open it from anywhere, bind
`omarchy-shell orla-http toggle` to a shortcut.

The engine is written in Rust and builds itself once when you enable the
widget, and again after updates. This needs `rust` and a connection to
crates.io the first time (`sudo pacman -S rust`). The build lives in
`~/.cache/orla/http-engine`. WebSocket needs libcurl 8.11. Scripts need
`quickjs-ng` and `bubblewrap`, file dialogs need Zenity, and the system
keyring needs `secret-tool`.

- **Inheritance** goes from workspace to environment, collection, folder and
  request. The closest value wins, for the base URL, variables, headers,
  authentication and settings. Write variables as `{{name}}`. Generated ones
  are `{{$guid}}`, `{{$timestamp}}`, `{{$isoTimestamp}}` and `{{$randomInt}}`.
- **Login tokens**: under **Tests → Save from the response**, save a JSON path
  such as `data.token` to a variable and use it as `{{accessToken}}`. You can
  also right-click a line of a JSON response.
- **Protect** on an environment asks before POST, PUT, PATCH, DELETE, CONNECT
  and GraphQL mutations. New workspaces have it on for Production.
- **Import** reads cURL, Postman 2.x, Insomnia 4 and 5, OpenAPI 3.0 and 3.1,
  and Orla exports, from a file, pasted text or an address. cURL commands are
  parsed and never run. Imported scripts stay off until you turn them on.
- **Export** writes Orla or Postman 2.1 files, without credentials unless you
  ask for them.
- **Scripts** use a subset of Postman's `pm` API: variables, `pm.request`,
  `pm.response`, `pm.test` and `pm.expect`. They have no network or file access.
- HTML previews show text and structure only, and load nothing.

| Shortcut | Action |
| --- | --- |
| Ctrl+Enter / Ctrl+. | Send / stop |
| Ctrl+L, Ctrl+K, F6 | Go to the URL, the request search, the next pane |
| Ctrl+T, Ctrl+W, Ctrl+Tab | New, close and next tab |
| Alt+1 … Alt+7 | Sections of the request |
| Ctrl+S, Ctrl+I, Ctrl+E | Save, import, next environment |
| Ctrl+F, Ctrl+Shift+F | Find, format the body |

Each request runs in its own process, which ends with the response. Closing
the panel ends WebSocket, SSE and collection runs. A plain request finishes
within its timeout.

### VPN Manager

Install [OpenVPN 3 Linux](https://github.com/OpenVPN/openvpn3-linux).
Use **Add profile…** for a trusted `.ovpn` or `.conf` file. **Connect**
shows progress and live logs. Browser authentication and interactive terminal
sign-in are available for profiles that require them.

In-panel username and password entry requires the OpenVPN 3 Python bindings.
**Remember this login** requires `secret-tool` and a Secret Service provider.
Use **Manage → Forget saved login** to remove saved credentials.

Closing Orla leaves VPN sessions connected. Removing a profile leaves its
source file intact. For multiple sessions using the same path, inspect
`openvpn3 sessions-list` before disconnecting.

## Privacy and permissions

Orla runs inside the Omarchy shell with your user account’s access.
It reads Hyprland window titles, workspaces and monitor state. Window previews
can show private content. Recent documents, reminder text and GitHub
notifications may also be visible during screen sharing.

| Data | Storage or access |
| --- | --- |
| Preferences, pins and folder paths | `~/.config/orla/settings.json` |
| Quick Notes and Reminders | Local JSON files in `$XDG_STATE_HOME/orla/`, normally `~/.local/state/orla/`. They contain plain text. |
| ClickUp | The token is stored in a private **plain-text** file, `clickup-token`, beside `clickup-workspace` under `$XDG_CONFIG_HOME/orla/` (normally `~/.config/orla/`). The token authenticates requests to ClickUp. |
| GitHub | The active `gh` account determines repository access. Favorites and comment acknowledgments are stored per account in Quickshell state. Explicit issue, notification and workflow actions update GitHub. |
| HTTP Client | Workspaces, history and cookies live under `$XDG_STATE_HOME/orla/http/`, readable only by you. Credentials go to the system keyring, or to `secrets.json` there without one. Text you write in request bodies and URLs is stored as typed, so use `{{variables}}` for passwords. The latest 40 response bodies stay in `~/.cache/orla/http/`. |
| VPN | Profile names and paths live in `~/.config/orla/vpn.json`. Optional saved logins use the system keyring. |
| Projects | The registry and run history live under `$XDG_STATE_HOME/orla/projects/`. Commands run as your user in transient systemd units. Review scripts before running them. |

Enable only the integrations you use. Review third-party widget code before
placing it in `~/.config/orla/plugins/`. Keep tokens, private project names
and screenshots of personal data out of bug reports.

## Update

```bash
omarchy plugin update marcelomaia.orla
```

Earlier versions could disable the built-in dock. Updating preserves that
choice. Run `omarchy plugin enable omarchy.dock` to bring it back.

Omarchy fetches and validates the plugin, then reloads it. If you still see
**Install authentication helper** after upgrading from an older version,
run `omarchy restart shell` once to clear the old interface. Rebuild the optional
Rust sampler if its source changed. If you installed the legacy Docker
helper, Orla no longer runs it. After checking that no other installation
uses it, ask your administrator to remove `/usr/local/lib/orla-docker-manager`.

If an older checkout cannot fast-forward, first check for local edits with
`git -C ~/.config/omarchy/plugins/marcelomaia.orla status`. Back up any edits
and local commits outside the plugin directory. For a checkout that predates
the repository history change, follow [Remove](#remove) and [Install](#install)
to get a fresh copy. Keep the configuration and state directories.

## Remove

Restore minimized windows first. If Status Center replaces your top bar,
turn off **Replace Omarchy's top bar with the status center** before disabling
the plugin. Back up any edits inside the checkout. Omarchy deletes the Git
checkout when removing the plugin.

```bash
"$HOME/.config/omarchy/plugins/marcelomaia.orla/orla" recover
omarchy plugin disable marcelomaia.orla
omarchy plugin remove marcelomaia.orla
```

To use the built-in dock again, run `omarchy plugin enable omarchy.dock`.
If you only want to pause Orla, disable it and later run
`omarchy plugin enable marcelomaia.orla`.

Removal leaves your configuration, notes, project history, keyring entries
and external accounts intact. Revoke unused tokens at the provider. Remove any custom keybindings
or CLI symlinks you created for Orla.

## Troubleshooting

- **Top bar missing** — Turn off **Replace Omarchy's top bar with the
  status center** in the widget settings. Disabling Status Center also
  restores the bar if Orla hid it in 1.1.0 or later. If the bar was already
  hidden before the update, run `omarchy toggle bar off` to show it.
- **Dock hidden** — Move the pointer to the configured edge and leave
  fullscreen mode. Check **Behavior → Auto-hide the dock**.
- **Missing widget** — Enable it in **Widgets** and check that its CLI tools
  are available to the Omarchy shell. Try **Refresh** after signing in.
- **Settings or layout changes missing** — Run `omarchy-shell shell reloadPlugins`.
  If the shell still displays cached QML, `omarchy restart shell` restarts the
  entire desktop shell, including the bar and other plugins.
- **Missing window** — Use `"$ORLA" recover` before removing or reinstalling.

```bash
omarchy plugin validate "$HOME/.config/omarchy/plugins/marcelomaia.orla"
omarchy plugin list --json
journalctl --user -b -t omarchy-shell -n 50 --no-pager
```

## Development

See the [widget API](PLUGINS.md) and the [project widgets guide](projects/README.md).
Orla listens for Hyprland events and uses the local request socket for
read-only queries, falling back to `hyprctl`. `"$ORLA" watch` emits complete
snapshots. With `--delta`, the first snapshot is complete and later updates
replace only the listed top-level fields, including empty arrays and nulls.
The dock adds `--commands` and sends its own requests to that process as JSON
lists on stdin, which avoids starting Python for every click.

### Optional Rust sampler

The System Monitor uses Python unless a local native executable is present.
Build it from the plugin directory with `rustc`. No Cargo dependencies are required.

```bash
cd "$HOME/.config/omarchy/plugins/marcelomaia.orla"
rustc --edition 2021 -O -C strip=symbols plugins/system-monitor/sampler.rs -o plugins/system-monitor/sampler-native
omarchy-shell shell reloadPlugins
```

The executable is ignored by Git. Move it out of the checkout and reload to
return to Python. Both samplers use a two-second interval.

### HTTP Client engine

The crate is in `plugins/http/engine`. It reads one JSON job from stdin and
writes JSON events to stdout, so it can be tried without the interface.
`python3 -m unittest tests.test_http_client` builds it and tests it against a
local server.

```bash
echo '{"action":"import","text":"curl https://example.com"}' | ~/.cache/orla/http-engine/release/orla-http
```

### Minimize effects

`WindowTransition.qml` draws them over the screen from a picture of the window.
Genie bends it with the shader in `shaders/`. After changing the source, build it
again with `qt6-shadertools`.

```bash
cd shaders
qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -b -o genie.vert.qsb genie.vert
qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o genie.frag.qsb genie.frag
```

### Experimental compositor transitions

With an ABI-compatible Grassfield compositor plugin loaded in Hyprland,
`"$ORLA" set grassfieldTransitions true` uses its Scale effect for eligible
minimizations and restores. This selects `shrink` in the shared plugin.
Orla falls back to its own transition when unavailable. **Reduce motion**
bypasses the integration. Set the option to `false` to return to QML transitions.

## Credits and license

Inspired by the [Grassfield dock](https://github.com/grassfieldhq/grassfield).
Screenshots show the running Orla QML interface in an isolated Quickshell
session with sample apps, notes and reminders. The demo uses the
[WhiteSur icon theme](https://github.com/vinceliuice/WhiteSur-icon-theme)
and the Sunset Lake wallpaper from Omarchy’s Tokyo Night theme.

Orla is released under the [MIT License](LICENSE).
