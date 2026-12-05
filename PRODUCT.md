# Docket: product

## Who and what for

One person, on their Windows PC and (stage 2) their Android phone, who used Todoist and wants all of it with nothing paywalled, plus things Todoist doesn't do: a grid view, a calendar of everything, a section for payments, contracts and expiry dates, and a complete history of every change.

## Stages

1. **The Windows app** (this release): everything except sync, the phone and Google Calendar.
2. **Sync and the Android app.** Sync goes through the owner's Google Drive (a hidden app folder). Every change in Docket is already recorded as a change with a hybrid clock, field by field, so devices will swap changes rather than whole databases and nothing is overwritten. The history screen is that same record.
3. **Google Calendar**, both ways.

## Constraints and decisions

- Built in Flutter, like Shiori and Sable, so the phone app shares the code.
- No shared projects or collaborators: everything is one person's.
- No AI features for now.
- The media section from the first plan is left out: it will be its own app.
- Todoist import goes through its API v1 and, later, the account-data ZIP. Records keep their Todoist ids (`td:<id>`), so importing again updates instead of doubling.
- Repeating dates use Docket's own reader of Todoist's phrases. A repeat it can't read keeps its date and is flagged in the task panel and the log.
- A regular "every" moves past today when an overdue repeating task is completed (as Todoist does); "every!" counts from the completion.

## Differences from STANDARDS.md and DESIGN.md (and why)

- **Repo is public**, as with Sable and Shiori: GitHub Actions on private repos was blocked by billing.
- **Package is a zipped folder** (`Docket\App\Docket.exe`), as Flutter's Windows apps need their DLLs beside the program.
- **Fonts:** Inter and JetBrains Mono are bundled; the other bundled fonts in DESIGN.md aren't yet. Fonts on the computer and fonts the owner adds work.
- **Colours for projects, labels and filters** use Todoist's 20 colours (not the 10 category colours), so imported projects keep their colours.
- **Priority colours** (p1 red, p2 orange, p3 blue) are Todoist's. They mean priority, not state.
- **Due-date colours** follow Todoist: overdue red, today green, tomorrow orange, this week violet.
- **The board layout** wraps its columns onto more rows instead of scrolling sideways.
- **Data folder** default is `%LOCALAPPDATA%\Docket`; attachments and exports sit beside the `App` folder.
- **Closing the window keeps Docket in the tray** by default, so reminders still pop up. Settings can make it quit.
- **Start with Windows** puts a shortcut in the Startup folder (no registry).
- **M** hides the rail and the side menu together.
- **Keys:** Docket adds Todoist's single-letter keys for the selected task (E complete, 1–4 priority, T today, Y tomorrow) and Q for quick add, plus G-then-letter to go to lists.

## Never in it

- Ads, accounts or a server of Docket's own.
- Permanent deletes of the owner's files: removed attachments go to the Recycle Bin; deleted tasks stay in the history and can be restored.
