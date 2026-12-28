# Testing the issue-review branch

Run `lua tests/regressions.lua` from the repository root (or `texlua tests/regressions.lua`). Run `python tests/layout.py` as well to check static XML tab ordering, bounds and header anchors. The regression suite runs the actual addon Lua with simulated WoW APIs, frames, libraries, timers and SavedVariables. It tests arithmetic, migration and event sequences rather than being a substitute for the game.

## In-game release checklist (Retail, interface 120007)

Back up `WTF/Account/.../SavedVariables/Accountant.lua` before upgrading an existing install. Do not release this branch until the following are tested in the game:

- Login with existing SavedVariables and on a clean install. Confirm current lifetime totals are unchanged, the first month/year are clearly labeled as partial, and current-day/week totals retain their valid data. Check the Spanish locale as well.
- Open and close via minimap, `/acc`, the close button, Escape and the keybind. Move, close, reopen, reload and lock the window. Check that the title and selector do not overlap; all seven tabs fit, in Session, Day, Week, Month, Year, Total, All Chars order; the faction and realm filters align; and labels are readable, including in non-English locales.
- Change the realm and faction filters, choose characters of the same name on different realms (shown as Name-Realm by default, with the optional Realm-Name display order; sorted by realm then name), and use the All Chars page buttons and row selection with more than 60 saved characters. Compare displayed totals to SavedVariables, including the Warband bank and cache boxes.
- Trade gold in both directions, accepting first and second; cancel a similar trade and collect unrelated gold. Make several rapid income and expense transactions and verify both amounts and categories. Measure addon CPU usage with the window hidden and open.
- Repair all using personal funds and a guild-funded repair (including unavailable guild funds); repair individual items with a normal merchant, mount vendor, Jeeves and an auto-hammer. Verify the exact personal debit appears once, including when the repair window is closed immediately. No personal spending should be logged if the guild covers the entire bill.
- Deposit/withdraw from the Warband bank and purchase a bank tab. Try rapid transfers, close the bank immediately, and verify account-money changes outside the bank do not create phantom expenses.
- Kill a dungeon/raid boss with the addon enabled; verify no Accountant-related ADDON_ACTION_BLOCKED errors. The managed-panel removal and global leak cleanup are a mitigation, not proof that all taint sources are eliminated. A taint log from the live client is needed if the problem remains.
- Verify the Accountant root (General) and the three subcategories Minimap & Data Broker, Characters, and Data & Reporting are present with no duplicate legacy pages. Test broker and minimap controls, calendar period selection, realm/name options, and character removal/merge confirmations with backed-up SavedVariables. Confirm a removed entry does not shift the selected merge characters; cancel an action without changing data. Test data reset confirmation and export under Data & Reporting.
- Change the date format between ISO, DD/MM/YYYY and MM/DD/YYYY. Verify Week Start, Tracking since/Period start directly above Revenue and character last-seen dates in All Chars. Confirm the dates fit, are not obscured by the search field, and the date format persists across reloads without changing stored dates or totals.
- Export, copy and paste the TSV into a spreadsheet. Confirm dates are ISO regardless of the selected display format. Verify rows contain existing aggregates and last saved balances, not fabricated timestamps.

## Outstanding scope

- Issue #18 (Black Market refunds): the report does not contain the actual sender/subject of the refund mail. The current addon also scans the entire inbox, not the exact collected message. A localized refund-mail example and in-game tests are needed to move this gold to the correct category without confusing ordinary auction refunds or personal mail.
- Issue #31: current month/year views, account-wide selection, broker formatting and window locking are included; last week/month/year views are not added. No detailed historical transactions exist to backfill them.
- Issue #40: export covers the available aggregate data; a future timestamped ledger/graph would require additional saved data from that point onward.
