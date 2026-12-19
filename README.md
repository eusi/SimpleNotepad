# <img width="64" height="64" alt="logo_small" src="https://github.com/user-attachments/assets/c4bc7c57-65e0-4ea3-941d-4c4d848e87fe" /> SimpleNotepad


An in-game notepad for notes, reminders, and useful links.

<img width="800" height="482" alt="snp" src="https://github.com/user-attachments/assets/2c20f83f-0636-4f56-90f2-4edf35f2ae36" />


**Supported clients:** Retail, Forever, Classic Era (including Hardcore and Season of Discovery), TBC Anniversary, and Mists of Pandaria Classic.


## Installation

1. **[CurseForge](https://www.curseforge.com/wow/addons/simplenotepad):** Install via the app.
2. **Manual:** Download the ZIP and extract the `SimpleNotepad` folder into your WoW client's `Interface/AddOns/` directory. Enable **SimpleNotepad** in the game's AddOns list.

## Features

- **Named notes** with tab navigation.
- Character-specific and **global notes** across your characters.
- **Share notes** with party and raid members, with a preview and accept/reject controls.
- **Undo/redo, copy/paste**, and clickable **WoW links**.
- **Text coloring**, **bullet lists** and **numbered lists**.
- **Custom fonts and text sizes** for comfortable reading.
- **Read-only notes** to prevent accidental edits.
- Reopen, rename, delete and even **recover** (deleted) notes.
- **Search notes** and text.
- **Movable, resizable window** with saved layout.
- **Minimize** to a draggable icon button.
- Optional draggable minimap icon and configurable key bindings.
- Titan Panel, Bazooka, minimap button collectors and WoW's addon list.
- Languages: English, German, French, Spanish, Portuguese, Italian, Russian, Korean, and Chinese.

[Full changelog](https://github.com/eusi/SimpleNotepad/blob/main/CHANGELOG.md)

## Settings

- **Style:** Modern, Classic or Forever theme.
- **Colors:** Custom background and accent colors for each style, reset available.
- **Opacity:** 10-100%, default **90%**.
- **Scale:** 65-150%, default **100%**.
- **Window lock:** Lock window position, size, and minimized button.
- **Show in foreground:** Bring the notepad a little further forward so other windows are less likely to cover it.
- **Open on startup:** Automatically open SimpleNotepad when you start or reload the game.
- **Auto-hide:** Hide toolbar and tabs, hover at the top to reveal them.
- **Previous/next buttons:** Show note navigation in the toolbar, off by default.
- **Automatic lists:** Continue bullet or numbered lists with Enter.
- **Minimap icon:** Show/hide.
- **Minimized button:** Addon icon or SNP text.
- **Note Footer:** Show lines, characters, and storage usage below the note.
- **Deleted notes:** Keep for 0, 7 or 30 days. **Restore all** requires confirmation.

## Controls

- `/snp`, `/sn`, `/simplenotepad`: Show/hide.
- `/snp search`: Toggle search.
- **Ctrl+F / Ctrl+N:** Search / new note.
- **Ctrl+C / Ctrl+X / Ctrl+V:** Copy / cut / paste, keeping text colors within SimpleNotepad.
- **Ctrl+Z / Ctrl+Y:** Undo / redo.
- **Ctrl+R:** Apply the currently selected text color to selected text.
- **Double-click:** Select a word in the note editor.
- **Tab:** Insert four spaces.
- **Enter:** Next search match / save note name / continue a list.
- **Escape:** Close search / cancel dialog / release text focus.
- **All notes:** Reopen, rename or delete notes, click outside the list to close it.
- **Tabs:** Long-press and drag to reorder, closing a tab keeps its note.
- **List button:** Apply bullets or numbers to the current or selected lines. Right-click changes the list type.
- **+**: Create a named note.

When you switch notes, each note keeps its scroll position for the current session.

## Sharing notes

Both players need SimpleNotepad 0.5.0 or newer and must be in the same party or raid. Open Sharing with the chain-link button.

1. **Recipient:** Open **Receive** and click **Start receiving** before the note is sent.
2. **Sender:** Open **Send**, select a note, and send it to the group.
3. **Recipient:** Preview the note and choose **Accept** to save a copy or **Reject** to discard it.

## Storage

- Notes, open tabs, and the selected note are saved per character.
- Toggle the globe next to a note in **All notes** to share it across characters on the same account and client. A highlighted globe means shared, a dim globe means character-only.
- Turning sharing off keeps the note on the current character and removes it from other characters on their next login. Deleting a shared note deletes it for all characters.
- Saved on logout or `/reload`, undo/redo lasts for the current session.

## Limits

These limits keep your notes quick to open, edit, and share without slowing down your game.

- **Notes:** 50 per character, including shared notes and closed tabs. Existing notes are kept.
- **Text:** 32 KB per note (~16 pages), 2 MB per character (~1,000 pages). Formatting and special characters use more space.
- **Titles:** 128 bytes (up to 128 characters).
- **Incoming:** Five pending notes, two simultaneous transfers.
- **Undo:** 20 steps, 1 MB per note, 8 MB total. Resets on `/reload` or restart.
- **Sending:** 35sec between sends. Notes over 20 lines/2 KB show a time estimate. Sending can take >5sec.

Cheers,<br>
sAks/eusi
