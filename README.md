# Docket

Tasks, plans, payments and contracts, without a paywall. Docket does what Todoist does (projects, sections, sub-tasks, labels, filters, priorities, repeating dates, reminders, comments and attachments) and adds a grid view, a calendar of everything, a payments/contracts/expiry section and a full history of every change.

Stage 1 is the Windows app. Stage 2 adds sync through your Google Drive and the Android app. Stage 3 adds Google Calendar.

## Install and update

1. Download `Docket-vX.Y.Z-windows.zip` from the [Releases](https://github.com/Sezekai/docket/releases) page.
2. Unzip it anywhere (for example `E:\Docket`). You get `Docket\App\Docket.exe`.
3. Run `Docket.exe`. There's no installer and nothing goes in the registry.

To update, replace the `App` folder with the new one. Your tasks and settings live outside it and stay.

## Bring everything over from Todoist

Settings → Import and export:

- **Import from Todoist:** paste your API token (Todoist: Settings → Integrations → Developer → Copy API token). Docket imports projects (archived ones too), sections, open tasks, every completed task back to when your account began, labels, filters, comments (including on completed tasks), attachments (downloaded into Docket), reminders and Todoist's activity log. Running it again only adds or updates what changed.
- **Add Todoist data export (ZIP):** the account-data ZIP Todoist emails you. It adds the older history the API doesn't give on the free plan. Nothing is doubled: things are matched by their Todoist ids.

## Where things live

| What | Where |
| --- | --- |
| The program | `<root>\App\Docket.exe` (replaced by each update) |
| Attachments | `<root>\Attachments` |
| Exports and backups you make | `<root>\Exports` |
| Tasks, history and settings (`docket.db`, `settings.json`, `appearance.json`) | `%LOCALAPPDATA%\Docket` |
| Daily database copies (14 days) | `%LOCALAPPDATA%\Docket\backups` |
| Logs | `%LOCALAPPDATA%\Docket\logs` |

`<root>` is the folder above `App`. Settings → Storage shows every place with its size, and can move the data folder and the attachments folder elsewhere.

## Features

**Lists:** Inbox, Today (with Overdue and a Reschedule button), Upcoming (a week strip and the next 60 days, payments included), Completed, projects and sub-projects with sections, labels, filters and search (titles, descriptions and comments). Favourites sit at the top of the side menu.

**Layouts:** every list can be a List, Board (columns wrap instead of scrolling sideways), Grid (cards, adjustable size) or Calendar (a month). Group by project, priority, date or label; sort by hand, date, priority, name or date added, either way; show completed tasks.

**Tasks:** title and description with light Markdown (bold, italic, code, links), due date and time, repeats, deadline, priority 1–4, labels, reminders, duration, location, sub-tasks at any depth, comments with attachments (drop files in). Drag tasks to reorder, into sections, onto board columns, onto days in Upcoming and the calendar.

**Quick add (Q):** one line that understands everything, highlighted as you type:
`Pay rent every 1st #Home /Bills @money p1 {dec 31} for 30m !1h`
- dates: `today`, `tom 5pm`, `next mon`, `in 3 days`, `jan 5`, `5/1`, `15th`, `end of month`, `next weekend`
- repeats: `every day`, `every weekday`, `every mon, wed`, `every other fri`, `every 2 weeks`, `every 1st and 15th`, `every last friday`, `every first monday`, `every jan 31`, `daily`, `fortnightly`, `every 3 months on the 1st`, `starting …`, `until …`; `every!` counts from when it was completed
- `#Project`, `/Section`, `@label`, `p1`–`p4`, `{deadline}`, `for 45m`, `!30m` (reminder before), `!5pm` (reminder at a time)

**Filters:** Todoist's query language: `today`, `tomorrow`, `overdue`, `no date`, `7 days`, `p1`, `#Project`, `##Project` (with sub-projects), `/Section`, `@label` (with `*` wildcards), `no labels`, `recurring`, `subtask`, `due before: jan 5`, `created after: -7 days`, `search: words`, combined with `&`, `|`, `!` and brackets; a comma makes separate lists.

**The task panel:** every detail, editable; sub-tasks; comments; the task's own history; and **Completed**: every time it was ticked off, with the date it was due, whether it was on time, and how often on average (repeating tasks keep all of these).

**Calendar:** day, week and month. Tasks with times sit at their time and length; all-day tasks, deadlines, completed tasks and payments sit on their day. Drag to move, double-click to add.

**Payments & contracts:** payments and subscriptions, contracts, and things that expire (passport, warranty, MOT…). Amount and currency, how often, next payment or renewal, end or expiry, notice period (with the last day to cancel), auto-renew, account used, category, notes, documents, reminders (days before). Totals a month and a year, what's due in 30 days, what ends soon. Mark paid moves the next date on and records the payment.

**History:** everything ever added, changed (with before and after), completed, reopened, moved, archived, deleted or restored, including what came from Todoist. Filter by kind, what, project, when, and search. Click a line to open the task; deleted things have Restore.

**Progress:** today and this week against your goals, streaks, karma, the last 14 days and 12 weeks, and what got done by project. Days off and holiday mode.

**Reminders:** Windows notifications for task reminders, an automatic one for tasks with a time, and payment/contract reminders. Closing the window keeps Docket in the tray so they still pop up (Settings can make closing quit instead). Docket can start with Windows.

**Backups:** export a full backup (every change and every attachment) and import it again (it merges, nothing is doubled), export tasks as CSV, everything as JSON, or one project as a Todoist template CSV; import Todoist CSVs.

**Undo:** Ctrl+Z takes back the last change, and toasts offer Undo.

## Keys

| Key | Does |
| --- | --- |
| K | Keyboard shortcuts |
| Q | Quick add |
| / or Ctrl+F | Search |
| G then I / T / U | Inbox, Today, Upcoming |
| G then C / P / H / S | Calendar, Payments, History, Progress |
| ↑ ↓ | Previous / next task |
| Enter | Open the task full page |
| E | Complete |
| 1 2 3 4 | Priority |
| T / Y | Due today / tomorrow |
| Delete | Delete (can be restored) |
| Ctrl+D | Duplicate |
| Ctrl+Z | Undo |
| Ctrl+A | Tick every task shown |
| D W N (calendar) | Day, week, month |
| F, F11 | Full screen |
| H | Hide panels |
| M | Show or hide the side menu |
| L | Log |
| S | Settings |
| Ctrl+W | Close |
| Esc | Close, innermost first |

## Building (developer)

```
flutter pub get
flutter test
flutter build windows --release
```

`DOCKET_ROOT` and `DOCKET_DATA` replace the root and data folders. `Docket.exe --selftest` makes sample data, checks the core, draws every screen, saves screenshots to the logs folder and writes `selftest.txt`. Every push to `main` builds, tests, self-tests and publishes a release named after the version in `pubspec.yaml`.
