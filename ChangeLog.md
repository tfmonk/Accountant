## v 12.0.0

---

### ⚠️ IMPORTANT: MONTH AND YEAR TOTALS ARE NOT RETROACTIVE

**Month and Year report the CURRENT calendar month and calendar year, not the previous month/year or a rolling 30/365-day period.** Month resets on the first day of each month; Year resets on 1 January.

**If you are upgrading from a version without these reports, tracking starts on your first login after upgrading to 12.0.0.** Previous income and expenditure CANNOT be included retrospectively. Your first month and year may therefore contain only partial totals, not the full calendar period. Your existing lifetime totals are preserved.

---

### Reporting and gold display

- Added calendar Month and Year reports alongside Session, Day, Week and Total, including category income, expenditure and net profit/loss. Month and Year appear between Week and Total. (#49, #53, #31)
- Added period-start and tracking-since information so partial month/year totals are clearly identified.
- Standardized the English financial summary and column heading to **Expenditure** (singular), matching Revenue. Removed the extra space before the colon in the Total Gold label and normalized its localization key across all locales.
- Added an account-wide **Date format** setting under Data & Reporting: YYYY-MM-DD (ISO), DD/MM/YYYY and MM/DD/YYYY. Applies to Week Start, Tracking since, Period start and character last-seen dates; saved dates and exported dates always use ISO 8601, independent of display preference.
- Added a **Use coin icons** option in General to switch gold, silver and copper between icons (the default) and the traditional g/s/c letters. Existing explicit preferences are retained. Added a separate **Gold only on broker** option that hides silver and copper on the broker without changing saved amounts. (#25)
- Added independent broker options for total gold, profit/loss and the minimap tooltip, with a reporting period selector for all six periods. The selector follows the ledger tab order while retaining the existing saved setting IDs. Improved broker balance and category tooltip calculations. (#25, #31)
- Added **Export saved totals** under Data & Reporting and the `/acc export` command. Copy tab-separated data for every saved character, category and period, including income/expenses in raw copper, period dates, last saved balances, cache amounts and last-seen dates. (#40)

### Characters and window layout

- Fixed overlapping Cache Box controls with independently spaced gold, silver and copper inputs and an Update button anchored to the copper field. The denomination labels now follow the coin icon/letter preference immediately without discarding pending numeric edits.
- Added a faint, fully bordered grid with horizontal row separators and vertical column dividers to the transaction and All Chars tables. Gold, silver and copper values use separate fixed positions inside the monetary cells in both icon and letter modes, with consistent right alignment and padding.
- Fixed connected-realm filtering, matching normalized realm names instead of partial name matches. Added the **All Realms** scope to include every saved realm across factions; realm/faction filters consistently apply to the character selector, ledger and totals. (#46, #37, #31)
- Character names now display as Name-Realm by default, with an account-wide **Show realm before character name** setting to switch to Realm-Name. Characters are always sorted by realm then character name, and same-name characters on different realms remain distinct.
- Added pagination to All Chars with previous/next arrows and a page counter above the reporting tabs. Totals include all matching characters, not just the visible page, and clicking a row opens that character's ledger. Removed the practical character-list row limit. (#4)
- Replaced the main character selector with an independent, scrollable dropdown with fixed-height rows, mouse-wheel scrolling and a draggable scrollbar. Avoids the shared Blizzard menu ScrollBox path observed to produce overlapping entries and secret-value/taint errors. Added a case-insensitive name/realm search box, including support for accented names and multiple search terms. Searching does not change the selected character or totals until a result is chosen.
- Widened and reorganized the main window, amount columns, character rows and filters. Fixed overlapping title/selector, truncated labels and tabs extending outside the frame. Seven independent fixed-width tabs remain within the window with a clear selected state.
- Moved the Week Start, Tracking since and Period start labels and dates into a single row directly above Revenue, below the character selector and search box.
- Aligned all summary labels and values with common left and right anchors; removed trailing padding from signed currency amounts so Total Gold and other balances align consistently. Gold, silver and copper now have independent fixed number and suffix columns across all summary rows, in both icon and letter modes.
- Added a window-position lock and saved/restored window placement. The window is clamped to the screen. Fixed the Toggle Accountant keybind, and unified opening/closing from the minimap, slash commands and window controls. (#31, #50)
- Added a single settings cog beside the close button, with a tooltip and direct access to Accountant settings. Minimap and addon-compartment right-click open the same settings page.

### Settings and character management

- Added a Support section below About in General settings, with a copyable GitHub issues URL for support, bug reports and feature requests. Translated the support text for all supported locales and corrected the Mexican Spanish locale filename reference.
- Consolidated settings into General, Minimap & Data Broker, Characters, and Data & Reporting. Removed duplicate legacy subcategories and grouped all character display, removal and merge settings together.
- Standardized the reporting-period dropdown and inline help to match the Start of Week dropdown.
- Added explicit confirmation for character removal and merging. The remove, merge-from and merge-to selectors start blank when settings are opened and reset when an action is requested, confirmed or cancelled. Confirmations store the exact character keys, preventing a shifted list from changing the intended target.
- Prevented invalid character selections, removing the current character and merging a character into itself. Merge retains the source record and includes all reporting periods; deletion and merging refresh the ledger and character lists. Clear-data and week-start operations also handle the updated data structure.

### Transaction tracking and migration

- Classify collected money using the individual mail header and auction invoice, rather than scanning the entire inbox. Track exact requested amounts through inbox updates/closure, split coalesced collections in request order, and expire or discard failed/ambiguous requests. Auction invoices take priority; localized Blizzard GlobalStrings replace addon-maintained mail subjects and detect sales, outbids, expired/cancelled auctions and known crafting-order subjects even when item names precede the text. Missing or unrecognized formats fall back to Mail; refunds remain revenue. Black Market refund classification still needs a verified mail example.
- Track normal auto-loot from LOOT_READY as well as LOOT_OPENED, and use localized player loot-money confirmations to match actual wallet gains even when the gold event arrives first. Handle shared loot, personal/guild shares and coalesced receipts without double counting; clear closed loot context and avoid treating item-only loot or other players' receipts as personal gold.
- Fixed gold from accepted trades being classified as Unknown when the trade window closes before the money event. Match the expected incoming/outgoing amount and discard cancelled or expired trades. (#56)
- Improved repair-cost classification for repair-all and individual repairs, including guild-fund fallback, partial personal debits, money/merchant/durability event ordering and early merchant closure. Match actual personal debits against the repair quote and confirmed reductions; ordinary purchases and buybacks invalidate stale repair evidence, and fully guild-funded repairs record no personal spending. Auto-repair calls during merchant opening retain the actual personal debit even when another addon repairs before Accountant receives MERCHANT_SHOW or the repair quote has already dropped to zero. Preserve pending repairs across junk-sale credits and reconcile combined wallet changes into gross Merchant revenue and Repair Costs only when new buyback receipts and repair evidence substantiate the split; failed or ambiguous sales do not invent revenue. (#51)
- Improved Warband bank accounting for asynchronous wallet and account-money events. Deposits and withdrawals are internal transfers rather than profit/loss; actual bank fees remain expenses. Allow wallet and Warband balance updates to arrive in separate frames, with a bounded settlement window for delayed transfer confirmations and immediate bank closure; only unmatched personal debits are logged as bank expenses. Ignore unrelated account-money changes outside the bank and include the Warband balance once in the main combined total.
- Fixed phantom Unknown revenue/expenditure equal to the entire wallet balance during logout, reload or world transitions. Preserve the last valid live balance, settle only previously observed pending bank changes and resume reconciliation on entering the world. Genuine transactions that reduce the wallet to zero are still recorded.
- Improved SavedVariables migration for existing and offline characters: preserve lifetime totals, initialize missing categories/periods and defaults, retain matching daily/weekly totals, and keep existing tab IDs, character keys and options.
- Fixed day/week rollover date handling, migrating valid older MM/DD/YY markers to ISO YYYY-MM-DD without resetting matching periods. Match incomplete legacy textual markers on a best-effort basis and preserve nonzero legacy day/week totals in `legacyPeriodBackup` before resetting ambiguous periods. The archive is not automatically counted or restored; incomplete last-seen markers are retained separately rather than assigned invented dates.
- Roll over day, week, month and year per character using the appropriate saved dates and configured week start, including while logged in. Keep independent last-seen dates and avoid backfilling new month/year reports from lifetime totals.
- Existing incorrect transactions are not automatically removed on upgrade; back up SavedVariables before updating.

### Performance, compatibility and maintenance

- Record normal gold changes immediately and coalesce window/broker refreshes instead of repeatedly rebuilding the UI for bursts of events. Avoid unnecessary period scans and aggregate calculations while retaining accurate individual changes. (#55)
- Removed the ledger from Blizzard's managed panel system and cleaned up unintended global variables to reduce the risk of UI taint and blocked actions, including reported boss-kill errors. This is a mitigation requiring live-client verification. (#52)
- Fixed Spanish (esES) locale registration and filename casing. Added 385 missing translations across all ten non-English locales for the new reporting, settings, confirmation messages and character search features. Every locale now defines exactly the English master keys, with the obsolete Spanish character removal key deleted; existing explicit English fallbacks are retained. Added automated locale completeness, obsolete key and format placeholder checks. (#71) (#54)
- Updated README with reporting, search, settings, export, migration and balance behavior. Added automated mocked-Lua regression tests and static XML layout tests, plus an in-game release checklist.
- Bumped the add-on version to 12.0.0 and updated the Retail TOC interface version to 120107 (WoW 12.1.7).

### Known limitations / follow-up

- #18: Black Market refund mail classification still requires a real localized refund-mail example and in-game verification.
- #31: Current month/year reporting, account-wide selection, broker formatting and window locking are implemented; previous week/month/year reports are not included.
- #40: Export includes stored aggregate totals and balances, not individual timestamped transactions or graphs. The existing format does not contain a historical transaction ledger.
- Back up SavedVariables before upgrading. The automated tests use simulated game APIs and static layout checks; live Retail testing of migration, event ordering, repairs, banking, trades and taint is still required (see tests/README.md).

## v 11.1.1

- Bump toc to 120007
- Update Local esES
- Some performance fixes for accountant

## v 11.1.0

- Bump toc to 120000
- Fix opening Accountant options

## v 11.0.6

- Update PLAYERBANKBAGSLOTS_CHANGED event to PLAYERBANKSLOTS_CHANGED due to 11.2 changes for player banks no longer having bags slots
- Reduce use of global variables within code
- Change changelog to markdown file
- Changed Interface version to 110200

## v 11.0.5

- Changed Interface version to 110100

## v 11.0.4

- Changed Interface version to 110007

## v 11.0.3

- Update logic for warband bank transactions, so deposits and withdrawals are not included in profit and loss.
- Add Accountant to the addon compartment frame.

## v 11.0.2

- Remove extra frame that is not needed as was displaying text in the wrong location.
- Update toc to include wago and Curse project IDs

## v 11.0.1

- Fix warband gold been added multiple times to total gold.

## v 11.0.0

- add New bank category to track bank deposits and withdrawals, and bank tab purchases.
- add Warband bank gold to the display and total Gold 

## v 10.2.8

- Fix opening options from minimap button
- Update Ace3 libraries
## v 10.2.7

- Changed Interface version to 110000
- Tidied Toc File Up

## v 10.2.6

- Changed Interface version to 100207
- Removed duplicate file load from toc causing an error (AceConfigDialog-3.0.xml)
- Update GetAddOnMetadata api name to C_AddOns.GetAddOnMetadata due to api depreciation 

## v 10.2.5

- Changed Interface version to 100200

## v 10.2.4

- Changed Interface version to 100105
- Updated ace libraries

## v 10.2.3

- Changed Interface version to 100100

## v 10.2.2

- Updated crafting order functionality to properly handle the crafting order mail for canceled orders.

- Fixed typo in change log for v 10.2.0

## v 10.2.1

- add missing semi colon in Accountant.lua for line 956 CRAFTINGORDERS_FULFILL_ORDER_RESPONSE

## v 10.2.0

- Add new functionality to support for crafting orders.

- Updated Russian and Chinese locales and added new locale strings to support crafting orders for all locales.

- Fixed issue for realms with a "-" in the name, (historical data will not be displayed, to display the old data update the Accountant.lua file in the WTF folder for the realm with the "-" in the name and remove it so Realm-Name becomes RealmName)

## v 10.1.2

- Changed Interface version to 100002

## v 10.1.1

- Revert faction name translation due to UnitFactionGroup returning English for faction name

## v 10.1.0

- Add support for localization using information provided on cureforge localization page - https://www.curseforge.com/wow/addons/accountant/localization

- Reformmated Locale lua files to make it easier to export from curseforge localization page.

- Removed redundant strings from Locale files.

- Changed locale string " " to "Merge Accountant data from one character to another" to better reflect what its used for.

- Add missing updates to ChangeLog.txt

- Updated Accountant version number in TOC file to 10.1.0

## v 10.0.2

- Change version number to make it easier to distingue updates seperate from game version to avoid confusion.

- add README.md file to git repo

## v 10.0.0.0.1

- Add fix to only display 15 characters on the All Character Tab to prevent errors with returning total for all characters on realm and removed some redundant libraries.

## v 10.0.0.0.0

- Updated ACE3 Libs

- Fixed issue with AccountantTabTemplate in Accountant.xml changed to inherit PanelTabButtonTemplate

- Updated toc to 10.0.0.0.0

## v 9.2.7.0.0

- Updated TOC

- Fixed formatting of Accountant.xml

- Updated AccountantFrameHordeToggleButton to InterfaceOptionsCheckButtonTemplate

- Updated AccountantFrameAllainceToggleButton to InterfaceOptionsCheckButtonTemplate

## v 9.0.1.0.0

- Updated TOC and added dark background.

## v 8.0.1.16

- Fixed LUA error when opening mail

## v 8.0.1.15

- Fixed the "All chars" tab not displaying the right values

- Changed the position for the total value text

## v 8.0.1.14

- Added localization that I forgot to add

## v 8.0.1.13

- Added toggleable net profit/loss button for the minimap button in the config

- Fixed week tab not displaying the right start day

## v 8.0.1.12

- Should have fixed accountant not showing up in data broker addons

## v 8.0.1.11

- Rewrote the plugin for some functionality

- toggleable minimap button added

- Minimap button is now easier to move around

- Localization changed, need help with translating again

## v 8.0.1.01

- Added config button to toggle login message

## v 8.0.1

- Started to update the addon for newer versions

