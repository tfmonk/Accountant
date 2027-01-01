<div align="center">

# Accountant

</div>

## Tracking gold in World of Warcraft
Are you one of those people that at the end of the week, just can't figure out where your gold went? 

Do you want to know what your biggest expenses are? 

Accountant is an independent Gold tracking addon that tells you exactly how much your trip to the auction has cost you, what you spend on taxi costs, what you have earned from quests and many other things.


## Independent tracking
Accountant tracks income and expenses by session, day, week, calendar month, calendar year and lifetime total. You can see your largest income and expenditure categories.

---

### ⚠️ IMPORTANT: MONTH AND YEAR TOTALS ARE NOT RETROACTIVE

**Month and Year report the CURRENT calendar month and calendar year, not the previous month/year or a rolling 30/365-day period.** Month resets on the first day of each month; Year resets on 1 January.

**If you are upgrading from a version without these reports, tracking starts on your first login after upgrading to 12.0.0.** Previous income and expenditure CANNOT be included retrospectively. Your first month and year may therefore contain only partial totals, not the full calendar period. Your existing lifetime totals are preserved.

---

Select **Date format** under Data & Reporting to display dates as YYYY-MM-DD (ISO, default), DD/MM/YYYY or MM/DD/YYYY. This account-wide setting changes only the visible dates, including period labels and character last-seen dates. Saved dates and TSV export dates remain ISO 8601 (YYYY-MM-DD; YYYY-MM and YYYY for stored month/year period identifiers). Changing the display format does not reset any totals.

When migrating from an older version, existing daily/weekly totals are retained if the stored date marker matches the current period. Valid older MM/DD/YY dates are converted to YYYY-MM-DD. Some legacy clients stored ambiguous eight-character dates (such as "Wed Dec "), which cannot distinguish dates within a month or year. Matching these legacy markers is best-effort; nonzero legacy day/week totals are also copied to each character's `legacyPeriodBackup` in SavedVariables before rollover. The archive is not included in displayed totals, and is not reapplied automatically. Incomplete old last-seen markers are preserved separately; the export leaves an unknown exact date blank rather than guessing.


## Quick Start
To open the Accountant window, type `/acc` into your chat and hit enter, use the minimap icon, or assign the **Toggle Accountant** keybind.

The **All Chars** tab includes connected realms. Enable **All Realms** in the window or under Characters in the addon options to see all saved characters across realms. The character dropdown uses a scrollable menu for long lists; type part of a character name, realm, or both in the adjacent search box to narrow it down. Characters are shown as Name-Realm by default; enable **Show realm before character name** under Characters for Realm-Name. This account-wide display preference does not change the realm-then-character sort order. Use the previous/next buttons to browse large character lists or click a character row to select its detailed ledger. The total includes every character in the selected realm/faction scope, regardless of the current page. The Warband bank is displayed separately and included once in the main window's combined total.

Click the cog next to the close button to open Accountant settings directly. Settings are organized into four pages under Accountant:

- **General**: toggle between coin icons (default) and the traditional g/s/c letters; existing explicit choices are retained, lock the window position, manage login messages and view version information.
- **Minimap & Data Broker**: minimap visibility, broker balance and profit/loss, reporting period, gold-only display and tooltip.
- **Characters**: realm scope, name format, character removal and merging. Remove and merge require confirmation. All three character selectors start blank each time the page is opened and are cleared when either action is requested, including cancelled confirmations. Merge adds the saved totals to the destination but does not remove the source record.
- **Data & Reporting**: start of week (changing it resets weekly totals), date display format, export and clear all data.

Use `/acc export` or **Export saved totals** under Data & Reporting to open a copyable tab-separated export of saved balances and income/expense totals by character, category and period. Amounts are raw copper. The export does not contain individual dated transactions; Accountant stores aggregates, not a transaction history. 


## Extra information
Accountant includes a "cache box" that will 'hide' gold from the total displayed in the main window or the LDB. It in no way changes the gold you have.

The money information is saved for each character on each realm. You must log in to each character before it can be shown in Accountant; balances for offline characters are their last saved values. Accountant retains the last valid wallet balance on logout or reload rather than recording transient zero balances during world transitions.

Accountant is Data Broker compliant.

Always make sure you are running the newest version of Accountant. See the [changelog](ChangeLog.md) for release notes.


## Issues & Features Requests
Please use: [https://github.com/tfmonk/Accountant/issues](https://github.com/tfmonk/Accountant/issues) for issues, features or comments


## Localization 
Please help localize Accountant by submitting a translation here [Localization Page](https://www.curseforge.com/wow/addons/accountant/localization) or raise a feature request using GitHub

## Donations
It's not necessary, but if you feel like supporting the development I'll gladly accept any amount.

[![Sponsor on GitHub](https://img.shields.io/badge/Sponsor%20on%20GitHub-EA4AAA?style=for-the-badge&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/tfmonk)

[![Donate on PayPal](https://www.paypalobjects.com/en_US/i/btn/btn_donateCC_LG.gif)](https://paypal.me/evilmouse102)


## Development tests

From the addon directory, run `lua tests/regressions.lua` (also works with `texlua`) and `python tests/layout.py`. These tests use mocked game APIs and static XML layout checks; see [the in-game checklist](tests/README.md) before releasing.
