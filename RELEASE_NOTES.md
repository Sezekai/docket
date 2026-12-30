# 1.4.12

- **If an update can't be installed, Docket says why and stays open.** You can try again without downloading it a second time. On the phone, this also covers Android's installer not opening.
- An update is only offered once its file for this device is there.
- An update you start in Docket's first minute no longer loses its download.

# 1.4.11

- **New logo:** a stack of paper seen from above with the top sheet ticked, in rose gold on plum. It's everywhere: in the app, the Windows icon, the taskbar and tray, the phone's app icon and its notifications.
- **New theme, Plum Rose** (Look → Themes), matching the logo. Its background (Plum rose) and accent (Rose gold) can also be picked on their own.
- **Fixed:** the taskbar and tray could keep showing an old logo after an update.
- **Fixed:** the phone's notifications were still using an older logo.

# 1.4.10

- **Phone app icon:** the page is bigger, about as tall as your other app icons. Its border and lines are thicker, so it no longer looks cut off on the left when it's shown small (in a folder's preview).

# 1.4.9

- **Phone app icon, properly this time:** it's now an Android adaptive icon. Your phone shows the whole page inside its rounded corners instead of enlarging it and cutting the edges off. There's still no square behind it.
- **Settings in sections.**
  - **Phone:** Settings is a short list (Sync with your PC, Reminders, Appearance, About and updates), and each opens its own page. Appearance is split into Themes, Colours, Font, and Shape.
  - **PC:** the sections are listed down the left, and one shows at a time.
- **Everything fits a phone with large text.**
  - Sliders take the whole width.
  - The font size buttons move under "Add font".
  - Background colours are two to a row, so their names fit.
  - Dialog buttons wrap onto a second line instead of running off the side.
- **What's new** in the update dialog is plain text, and shows only the versions newer than yours.

# 1.4.8

- **Phone app icon:** the whole page now fits inside the rounded corners your phone gives app icons, instead of having its corners and edges cut off.
- You can install this from inside Docket: Settings → About → **Update**.

# 1.4.7

- **Update from inside Docket.** When there's a newer version, press **Update** (in the message at start-up, the status bar, or Settings → About):
  - **PC:** it downloads from GitHub with a progress bar, percentage, speed, time elapsed and time left (Stop cancels it), checks the download is complete and undamaged, then asks to **Restart now** or **When I quit Docket**. Docket closes for a few seconds, the new version goes in place of the old `App` folder, and Docket opens again. Your tasks, settings and attachments aren't touched. If anything goes wrong, the old version is put back and Docket says why next time it opens. Windows doesn't show a "protected your PC" warning, because Docket downloads the update itself.
  - **Phone:** it downloads the new APK with the same progress, then Android's installer opens; press **Install**. The first time, Android asks you to allow installing from Docket.
  - After an update Docket says "Updated to …".
- **Tether can update Docket from your phone** (Tether 1.1.0 or later): Tether closes Docket properly, updates it and opens it again if it was open.
- `Docket.exe --quit` closes a running Docket properly (Tether uses this).
- This is the last version you need to install by hand: unzip it over your Docket folder (replace `App`) once, and from then on use Update.

# 1.4.6

- **New logo:** a page with a folded corner and a short checklist, in navy with ice-blue marks, everywhere: in the app, the taskbar, the tray, the phone's app icon and its notifications.
- **Two new themes** in Look → Themes: **Midnight Ice** (matching the logo) and **Forest Gold** (gold on dark green). Their backgrounds (Navy, Pine) and accents (Ice, Gold) can also be picked on their own.

# 1.4.5

- **Logo:** no square behind it any more. The docket itself now fills the full height (same shape), with a thin violet-to-blue edge so it shows on dark backgrounds. The same everywhere: in the app, the taskbar and tray, the exe and the phone's app icon.
- **Updates:** Docket checks GitHub for a newer version each time it starts, on the PC and the phone. If there is one, a message says so with an Update button, which opens the download page so you can install it yourself. Nothing is downloaded by itself.
  - PC: Settings → About shows your version, Check for updates and Update; the status bar shows "Update to …" while there's a newer one.
  - Phone: Settings → About does the same, and the Settings tab gets a dot when there's an update.

# 1.4.4

Phone:
- The add-task sheet sits just above the keyboard when it's open, and above the phone's navigation bar when it's closed, instead of sinking to the very bottom.
- Date, deadline, labels, project, priority, reminders and duration pickers and all menus now come up from the bottom as a sheet. The keyboard closes first so they have the whole screen; they're never hidden behind the keyboard or cut off, and they scroll if there's more than fits.
- Pickers no longer open the keyboard by themselves: it only comes up when you tap a search or date box.

# 1.4.3

- **Adding the Todoist data export is now safe to do after you've been using Docket.** It reads Todoist's real export layout and shows what it will add before anything changes. It only adds history (past completions, changes and additions) and, if you want, older completed tasks Docket never had. Anything Docket has or had (tasks, projects, labels, filters, reminders, including ones you've edited, completed or deleted) is never changed or brought back, and no labels are made. Adding the same export twice adds nothing the second time.
- History entries from the same moment keep their own order.

# 1.4.2

- Middle-click a task (in any list, board or grid, or a sub-task or parent in the side panel) to open it in its own window.
- The docket inside the logo is a little bigger.

# 1.4.1

- The logo is back to the original design (a dark docket on a rounded square), now always in the violet-to-blue gradient: in the app, the window and taskbar, the tray, the exe and the phone's app icon. It no longer changes with the accent colour.

# 1.4.0

- **New logo and app icon:** the docket itself, with no square behind it, in the accent gradient (the app icon in lime to teal), with a black heading line, a fainter tear line right across, a black tick and an outline. It's bigger in the sidebar too.
- **Task panel:**
  - Click a task to open it on the right; click it again to close it. Clicking empty space in the list closes it too.
  - Double-click a task, or press the new open-in-window button, to open it in its own window over the app. In that window, sub-tasks and the tasks above open in the same window, and a button puts it back in the side panel.
  - Sub-tasks show as a tree: an arrow opens a sub-task's own sub-tasks.
  - A sub-task shows the tasks it sits under at the top (all the way up), and clicking one goes back to it.
  - The project name uses all the room there is and is only shortened when it really doesn't fit. The panel's buttons always sit right at the edge and are the same size as the window buttons.
  - More space before the sub-tasks.
- **Buttons along the top of each page** are all the same size, with the same box and edge.
- **Projects in the sidebar** have an arrow that shows their sub-projects and sections. Click a section to see just its tasks.
- **Make it its own project:** right-click (or the ··· button) a sub-project in the sidebar or the project page, or a section in the sidebar or its heading in the list, to turn it into a project of its own. Undo is in the popup and History.
- **All tasks**, below Upcoming (and in Browse on the phone): no date first, then overdue, then each day that has something on it. Every heading folds shut with its arrow (on the phone, tap the heading).

# 1.3.2

Phone:
- Settings has its own tab at the bottom, with Sync, Reminders and all the Appearance settings in one place.
- Appearance fits the screen: one column, with rows wrapping instead of running off the side. Fonts that only exist on Windows aren't listed.
- Browse rows are about 30% shorter.
- Task pages: the project and section show in full, with a back arrow and bigger icons, more space around the edges and bigger touch targets. The clear (×) buttons show without needing hover.
- Ticking a task off no longer shows an Undo popup (History still has it).
- History, Payments and other pages fit the phone: a back arrow, filters that wrap onto more lines, payment tiles two to a line, and no sideways scrolling. Links in History open the task as its own page, and a payment opens as its own page.
- Buttons and controls are never smaller than a comfortable touch target.

PC:
- A sync button at the top right of every page, like the phone's: it shows the sync state, syncs when clicked, and shows a ring with the % while it runs (hover for the time taken and left). If sync isn't set up, it opens Settings.

# 1.3.1

- Docket's Google sign-in is now built in: Settings → Sync → Connect Google Drive works straight away, on the PC and the phone.
- The first signed Android release (`Docket-v1.3.1-android.apk`). Later versions install over it and keep your tasks.

# 1.3.0

Stage 2: sync and the phone.

- **Sync through Google Drive.** Settings → Sync → Connect Google Drive. Changes go up a few seconds after you make them and come down every few minutes. They merge field by field, so edits on two devices don't overwrite each other. Only Docket's own hidden Drive folder is used. The status bar shows when it last synced, and a progress bar with %, time taken and time left while it runs.
- **The Android app.** Today, Upcoming, Browse (Inbox, projects, labels, filters, payments, history) and Search, with the same task details and quick add as the PC. Tap the circle or swipe right to complete. Pull down to sync.
- **Phone reminders.** Reminders and payment alerts go off even when Docket is closed. The phone syncs in the background about every 15 minutes, so tasks added on the PC remind you on the phone too.
- Attachment files stay on the device they were added on for now.

# 1.2.1

- Page headings are laid out like Todoist's: the buttons sit along the top on the right, with a bigger title and a clear gap above the list.

# 1.2.0

- Upcoming is now one continuous list from today. The arrows and the week strip scroll to a week, so you can always scroll back up to this week. The strip follows the list as you scroll.
- The left bar now shows each section's name next to its icon and is wider to fit.
- The rows in the lists sidebar (Inbox, Today, projects and so on) are about 30% shorter, with the icons and text kept at the same size.
- Every page now keeps a margin at the top.

## Docket 1.1.0

- Keyboard shortcuts work all the time now. Before, they stopped once you'd clicked in a text box.
- Filters understand `priority 1`…`priority 4` (as Todoist writes them), `no section`, and names with `&` written as `\&` (`#Personal \& Home`).
- Grid view fills each row with cards, and the title gets the card's full width (the project moves under it). The board's columns share the space and grow up to 560 px each.
- The list view (and Upcoming) sits in the middle with margins either side. View → List width sets how wide it goes.
- The side menu is wider, with bigger items, icons and text. The rail is bigger too.
- The logo, the taskbar icon and the tray icon follow your accent colour.
- Bigger text in Appearance now makes all the text bigger, the smallest included, along with icons, buttons and row heights.
- Tidier alignment: tick circles line up with the task's first line, and "Add task" lines up with the tick circles. Quick add has more room between the name and the description.

## Docket 1.0.2

- Fixed: importing from Todoist failed straight away with "HTTP headers are not mutable". The whole import is now tested against a pretend Todoist before each release.

## Docket 1.0.1

- On a narrow window (or with a task open beside a list), a screen's buttons move onto their own line under the title instead of squeezing it.

## Docket 1.0.0: the Windows app

The first version: everything Todoist does, without a paywall, plus a grid view, a calendar of everything, payments and contracts, and a full history.

- Inbox, Today, Upcoming, Completed, projects and sub-projects with sections, labels, filters (Todoist's query language) and search.
- List, board, grid and calendar layouts for every list, with grouping, sorting and completed tasks.
- Quick add that understands dates, repeats, #projects, /sections, @labels, priorities, deadlines, durations and reminders.
- A task panel with every detail, sub-tasks, comments with attachments, the task's history, and every time it was completed.
- Calendar: day, week and month, with drag to move.
- Payments, contracts and expiry dates, with totals, notice dates and reminders.
- History of every change, with restore.
- Progress: goals, streaks, karma and charts.
- Windows reminders, tray icon, start with Windows.
- Import from Todoist (API token, and later the data-export ZIP), backups, CSV and JSON export, Todoist CSV import.
- Full Appearance screen: themes, colours, accent gradients, fonts, corners and density.
