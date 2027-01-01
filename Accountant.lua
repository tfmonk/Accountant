-- ------------------------------------------------------------------------------ --
--                                 Accountant                                     --
--                http://www.curse.com/addons/wow/accountant                      --
--                                                                                --
--    All Rights Reserved* - Detailed license information included with addon.    --
-- ------------------------------------------------------------------------------ --

local SC = Accountant

SC = LibStub("AceAddon-3.0"):NewAddon(SC, "Accountant", "AceConsole-3.0")
local L = LibStub("AceLocale-3.0"):GetLocale("Accountant")
local AceConfigDialog = LibStub("AceConfigDialog-3.0")
local AceConfig = LibStub("AceConfig-3.0")
local icon = LibStub("LibDBIcon-1.0")

SC.DEV = true;

SC.data = nil;
SC.MaxRows = 15
SC.characterPage = 1
SC.mode = "";
SC.current_money = 0;
SC.last_money = 0;
SC.got_name = false;
SC.current_tab = 1;
Accountant.player = "";
SC.show_toons = ""
SC.could_repair = false;
SC.repair_cost = 0;
SC.bankopened = false;
SC.bankcash = 0;
SC.bankwarbandcash = 0;

-- Only the presentation is throttled; gold is recorded at the event.
local refreshPending = false
local bankRefreshPending = false
local bankRefreshGeneration = 0
local pendingBankCash, pendingBankBalance
local bankClosing = false
local BANK_SETTLE_TIMEOUT = 1.5
-- PLAYER_LEAVING_WORLD can report a transient zero balance during teardown.
-- Never sample GetMoney until PLAYER_ENTERING_WORLD has made the player live.
local worldActive = false
local tradeExpected, tradeExpires
local mailOpen, pendingMail = false, {}
local MAIL_COLLECTION_TIMEOUT = 5
local lootOpen, lootSawCoins, lootReceived = false, false, false
local lootGraceUntil
local pendingLoot, recentLootMoney = {}, {}
local LOOT_CONFIRM_TIMEOUT = 2
local repairAttempt, repairCandidate, confirmedRepair, repairObservation
local repairPurchaseUntil, repairClosedAt, repairOpenedAt
local REPAIR_TIMEOUT = 2
local REPAIR_OPENING_WINDOW = 0.5
local vendorBurst
local lastPeriodDay
local tmpstr = "";

--local cdate = date("%d/%m/%y");

SC.verbose = false;
SC.show_events = false; -- could generate a lot of output!
SC.show_setup = false;
SC.show_mode = false;

function SC.TableContainsValue(table, value)
	if table and value then
		local i,v
		for i, v in pairs(table) do
			if v == value then
				return i;
			end
		end
	end
	return nil
end

local function RealmKey(realm)
	return (realm or ""):gsub("[%s%-]", ""):lower()
end

local function CharacterRealm(player)
	return type(player) == "string" and player:match("^(.-)%-")
end

local function MatchRealm(player, realm)
	return CharacterRealm(player) ~= nil and RealmKey(CharacterRealm(player)) == RealmKey(realm)
end

local function IsCharacter(record)
	return type(record) == "table" and type(record.options) == "table" and type(record.data) == "table"
end

function SC.RefreshConnectedRealms()
	SC.connectedRealms = {[RealmKey(SC.Realm)] = true}
	local getRealms = C_AutoComplete and C_AutoComplete.GetAutoCompleteRealms or GetAutoCompleteRealms
	if getRealms then
		local realms = {getRealms()}
		if type(realms[1]) == "table" then realms = realms[1] end
		for _, realm in ipairs(realms) do
			if type(realm) == "string" then SC.connectedRealms[RealmKey(realm)] = true end
		end
	end
end

function SC.CharacterVisible(player, record, selectedOnly)
	if not IsCharacter(record) then return false end
	local faction = record.options.faction
	local factionVisible = ((faction == "Alliance" or faction == L["Alliance"]) and SC.ShowAlliance)
		or ((faction == "Horde" or faction == L["Horde"]) and SC.ShowHorde)
	-- Neutral/legacy unknown factions are included only when neither faction is filtered out.
	if not factionVisible and faction ~= "Alliance" and faction ~= L["Alliance"]
		and faction ~= "Horde" and faction ~= L["Horde"] then
		factionVisible = SC.ShowAlliance and SC.ShowHorde
	end
	if not factionVisible then return false end
	if not SC.ShowAllRealms and not MatchRealm(player, SC.Realm)
		and not (SC.connectedRealms and SC.connectedRealms[RealmKey(CharacterRealm(player))]) then
		return false
	end
	return not selectedOnly or SC.show_toons == SC.AllDropdown or SC.show_toons == player
end

-- The account-wide display preference is independent of the legacy
-- Realm-Name keys used by SavedVariables, options and character selection.
function SC.IsRealmFirst()
	return type(Accountant_Options) == "table" and Accountant_Options.realmFirst == true
end

function SC.CharacterLabel(player)
	if type(player) ~= "string" then return "" end
	if SC.IsRealmFirst() then return player end
	local realm, name = player:match("^([^-]+)%-(.+)$")
	return name and (name.."-"..realm) or player
end

local function CompareCharacters(a, b)
	local aRealm, bRealm = RealmKey(CharacterRealm(a)), RealmKey(CharacterRealm(b))
	if aRealm ~= bRealm then return aRealm < bRealm end
	local aName = (a:match("^[^-]+%-(.+)$") or a):lower()
	local bName = (b:match("^[^-]+%-(.+)$") or b):lower()
	if aName ~= bName then return aName < bName end
	return a < b
end

function SC.CharacterOptionLabels()
	local labels = {}
	for i, player in ipairs(SC.AllToons) do labels[i] = SC.CharacterLabel(player) end
	return labels
end

-- Existing character tab ID 5 is retained for saved settings.
function SC.TabMode()
	if SC.current_tab == 5 then return nil end
	return SC.log_modes[SC.current_tab > 5 and SC.current_tab - 1 or SC.current_tab]
end

-- Blizzard supplies the subject templates in the client's own language.
-- Match the full formatted subject, including languages that put the item
-- first. Escape literal Lua pattern characters and handle positional tokens.
local function MailSubjectMatches(subject, template)
	if type(template) ~= "string" or template == "" then return false end
	local pattern, literal, i = {"^"}, false, 1
	while i <= #template do
		local char = template:sub(i, i)
		if char == "%" then
			local token = template:sub(i):match("^%%(%d+%$[sd])") or template:sub(i):match("^%%([sd%%])")
			if not token then return false end
			local kind = token:sub(-1)
			if kind == "s" then
				pattern[#pattern + 1] = ".+"
			elseif kind == "d" then
				pattern[#pattern + 1] = "%d+"
			else
				pattern[#pattern + 1] = "%%"
				literal = true
			end
			i = i + #token + 1
		else
			if ("^$()%.[]*+-?"):find(char, 1, true) then char = "%" .. char end
			pattern[#pattern + 1] = char
			if char:find("%S") then literal = true end
			i = i + 1
		end
	end
	-- A missing or generic format such as "%s" cannot identify system mail.
	if not literal then return false end
	pattern[#pattern + 1] = "$"
	return subject:match(table.concat(pattern)) ~= nil
end

-- CHAT_MSG_MONEY includes other players' receipts too. Match only the
-- client's own loot templates and the localized representation of actual coin.
local function LootAmountText(message, template)
	if type(template) ~= "string" or template == "" then return nil end
	local pattern, positions, nextPosition, literal, i = {"^"}, {}, 1, false, 1
	while i <= #template do
		local char = template:sub(i, i)
		if char == "%" then
			local token = template:sub(i):match("^%%(%d+%$s)") or template:sub(i):match("^%%([s%%])")
			if not token then return nil end
			if token == "%" then
				pattern[#pattern + 1] = "%%"
				literal = true
			else
				positions[#positions + 1] = tonumber(token:match("^(%d+)%$")) or nextPosition
				nextPosition = nextPosition + 1
				pattern[#pattern + 1] = "(.+)"
			end
			i = i + #token + 1
		else
			if ("^$()%.[]*+-?"):find(char, 1, true) then char = "%" .. char end
			pattern[#pattern + 1] = char
			if char:find("%S") then literal = true end
			i = i + 1
		end
	end
	if not literal or #positions == 0 then return nil end
	pattern[#pattern + 1] = "$"
	local captures = {message:match(table.concat(pattern))}
	for n, position in ipairs(positions) do
		if position == 1 then return captures[n] end
	end
end

local function NormalizeLootCoinText(text)
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	text = text:gsub(" ", " "):gsub(" ", " ")
	-- Accept thousands grouping and the optional comma between denominations;
	-- the result must still match GetCoinText for the candidate copper amount.
	local changed
	repeat
		text, changed = text:gsub("(%d)[,%. ](%d%d%d)", "%1%2")
	until changed == 0
	return text:gsub(",", ""):gsub("%s+", " "):match("^%s*(.-)%s*$")
end

local function LootCoinAmount(text)
	if not GetCoinText then return nil end
	text = NormalizeLootCoinText(text)
	local numbers = {}
	for digits in text:gmatch("%d+") do numbers[#numbers + 1] = tonumber(digits) end
	if #numbers < 1 or #numbers > 3 then return nil end
	-- Coin text omits zero denominations. Try the seven nonempty subsets,
	-- validating the localized currency names/order rather than guessing them.
	local factors = {10000, 100, 1}
	for mask = 1, 7 do
		local amount, n, valid = 0, 0, true
		for i, factor in ipairs(factors) do
			if math.floor(mask / 2^(i-1)) % 2 == 1 then
				n = n + 1
				local value = numbers[n]
				if not value or value <= 0 or (factor ~= 10000 and value >= 100) then valid = false; break end
				amount = amount + value * factor
			end
		end
		if valid and n == #numbers and amount > 0 and amount < 2^53
			and NormalizeLootCoinText(GetCoinText(amount, " ")) == text then return amount end
	end
end

local function LootReceiptAmount(message)
	-- Some combat chat payloads may be secret on modern Retail clients.
	if (issecretvalue and issecretvalue(message)) or type(message) ~= "string" then return nil end
	for _, key in ipairs({"YOU_LOOT_MONEY_GUILD", "LOOT_MONEY_SPLIT_GUILD", "YOU_LOOT_MONEY", "LOOT_MONEY_SPLIT"}) do
		local text = LootAmountText(message, _G[key])
		local amount = text and LootCoinAmount(text)
		if amount then return amount end
	end
end

local function ObserveLootSlots()
	if not GetNumLootItems or not GetLootSlotType then return end
	local moneyType = Enum and Enum.LootSlotType and Enum.LootSlotType.Money or 2
	for i = 1, GetNumLootItems() do
		if GetLootSlotType(i) == moneyType then lootSawCoins = true; return end
	end
end

local function PruneLootMoney(now)
	for _, queue in ipairs({pendingLoot, recentLootMoney}) do
		while queue[1] and queue[1].expires < now do table.remove(queue, 1) end
	end
end

local function MatchLootReceipts(amount)
	PruneLootMoney(GetTime())
	local total = 0
	for i, entry in ipairs(pendingLoot) do
		total = total + entry.amount
		if total == amount then
			for _ = 1, i do table.remove(pendingLoot, 1) end
			return true
		elseif total > amount then break end
	end
	return false
end

local mailSubjectFormats = {
	AH = {
		"AUCTION_SOLD_MAIL_SUBJECT", "AUCTION_OUTBID_MAIL_SUBJECT",
		"AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT",
		"AUCTION_WON_MAIL_SUBJECT", "AUCTION_INVOICE_MAIL_SUBJECT",
	},
	CO = {
		"CONSORTIUM_CANCEL_MAIL_SUBJECT_FMT", "CONSORTIUM_REJECT_MAIL_SUBJECT_FMT",
		"CONSORTIUM_EXPIRE_MAIL_SUBJECT_FMT", "CONSORTIUM_FULFILL_MAIL_SUBJECT_FMT",
		"CONSORTIUM_AUTO_FULFILL_MAIL_SUBJECT_FMT",
	},
}

-- A collection request identifies the exact inbox index. Capture its header
-- in a secure post-hook, before the asynchronous server response changes it.
-- Never classify other gold based on unrelated messages in the inbox.
local function MailCollectionMode(index, subject, canReply)
	local invoiceType = GetInboxInvoiceInfo and GetInboxInvoiceInfo(index)
	if invoiceType == "seller" or invoiceType == "seller_temp_invoice" or invoiceType == "buyer" then
		return "AH"
	end
	-- Only match subject templates for system mail, not player replies.
	-- Missing client globals or unknown subjects safely fall back to Mail.
	if type(subject) == "string" and not canReply then
		local matched
		for mode, names in pairs(mailSubjectFormats) do
			for _, name in ipairs(names) do
				if MailSubjectMatches(subject, _G[name]) then
					if matched and matched ~= mode then return "MAIL" end
					matched = mode
					break
				end
			end
		end
		if matched then return matched end
	end
	return "MAIL"
end

local function PruneMailCollections(now)
	while pendingMail[1] and pendingMail[1].expires < now do
		table.remove(pendingMail, 1)
	end
end

local function QueueMailCollection(index)
	if not worldActive or not SC.got_name or not SC.data or not mailOpen then return end
	if type(index) ~= "number" or index < 1 then return end
	local _, _, _, subject, amount, _, _, _, _, _, _, canReply = GetInboxHeaderInfo(index)
	if type(amount) ~= "number" or amount <= 0 then return end
	local now = GetTime()
	PruneMailCollections(now)
	pendingMail[#pendingMail + 1] = {
		amount = amount, mode = MailCollectionMode(index, subject, canReply),
		expires = now + MAIL_COLLECTION_TIMEOUT,
	}
end

local function MatchMailCollections(diff)
	local now = GetTime()
	PruneMailCollections(now)
	if diff <= 0 or not pendingMail[1] then return nil end
	-- Match a FIFO prefix exactly. A single PLAYER_MONEY event may contain
	-- several queued collections (e.g. an Open All operation).
	local sum = 0
	for i, entry in ipairs(pendingMail) do
		sum = sum + entry.amount
		if sum == diff then
			local matched = {}
			for _ = 1, i do matched[#matched + 1] = table.remove(pendingMail, 1) end
			return matched
		elseif sum > diff then
			break
		end
	end
	-- An ambiguous wallet increase must not borrow a category from a stale
	-- mail request. Keep the ordinary context classification for this delta.
	pendingMail = {}
	return nil
end

-- Actual new buyback entries provide sale prices. Unlike a bag item's
-- theoretical vendor value, they only appear after a successful sale.
local function BuybackSnapshot()
	if not GetNumBuybackItems or not GetBuybackItemInfo then return nil end
	local items = {}
	for i = 1, GetNumBuybackItems() do
		local name, icon, price, count = GetBuybackItemInfo(i)
		if not name or type(price) ~= "number" or price < 0 or type(count) ~= "number" then return nil end
		local link = GetBuybackItemLink and GetBuybackItemLink(i) or name
		local key = table.concat({link, tostring(icon), tostring(price), tostring(count)}, "\031")
		local entry = items[key] or {count = 0, price = price}
		entry.count = entry.count + 1
		items[key] = entry
	end
	return items
end

local function GetVendorBurst(newInteraction)
	local now = GetTime()
	if vendorBurst and not (newInteraction and vendorBurst.closed) and now <= vendorBurst.expires and vendorBurst.day == date("%Y-%m-%d") then return vendorBurst end
	vendorBurst = {expires = now + REPAIR_TIMEOUT, day = date("%Y-%m-%d"),
		snapshot = BuybackSnapshot(), sales = 0, net = 0, raw = {}, generation = 0, requested = 0, requestsKnown = true}
	return vendorBurst
end

local function ScheduleVendorBurst(burst)
	if not burst or not burst.repair or not burst.saleHint then return end
	burst.generation = burst.generation + 1
	local generation = burst.generation
	C_Timer.After(0.5, function()
		if vendorBurst == burst and burst.generation == generation then
			SC.ReconcileVendorBurst(burst)
		end
	end)
end

local function ObserveVendorSales()
	local burst = vendorBurst
	if not burst or GetTime() > burst.expires or not burst.saleHint or burst.closed then return end
	local current = BuybackSnapshot()
	if not current then burst.snapshot = nil; return end
	if burst.snapshot then
		for key, entry in pairs(current) do
			local before = burst.snapshot[key]
			local added = entry.count - (before and before.count or 0)
			if added > 0 then burst.sales = burst.sales + added * entry.price end
		end
	end
	burst.snapshot = current
	ScheduleVendorBurst(burst)
end

local function OnVendorContainerUse(bag, slot)
	if not worldActive or not SC.got_name or not SC.data then return end
	if not (SC.could_repair or (CanMerchantRepair and CanMerchantRepair())) then return end
	if InRepairMode and InRepairMode() then return end
	local burst = GetVendorBurst(true)
	burst.saleHint = true
	-- A still-present slot can supply a proposed price; it is not revenue
	-- until independently confirmed by a newly added buyback entry.
	local item = C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, slot)
	local price = item and item.hyperlink and C_Item and C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(item.hyperlink))
	if type(price) == "number" and price > 0 and type(item.stackCount) == "number" and item.stackCount > 0 then
		burst.requested = burst.requested + price * item.stackCount
	else
		burst.requestsKnown = false
	end
	ObserveVendorSales()
end

local function OnVendorSellAll()
	if not worldActive or not SC.got_name or not SC.data then return end
	if not (SC.could_repair or (CanMerchantRepair and CanMerchantRepair())) then return end
	local burst = GetVendorBurst(true)
	burst.saleHint = true
	-- The native batch does not identify individual requested item prices.
	-- Only match an independently known repair quote in this case.
	burst.requestsKnown = false
	ObserveVendorSales()
end

local function AddVendorChange(burst, mode, diff)
	if not SC.data[mode] then mode = "OTHER" end
	local amounts = burst.raw[mode] or {In = 0, Out = 0}
	local dir = diff > 0 and "In" or "Out"
	amounts[dir] = amounts[dir] + math.abs(diff)
	burst.raw[mode] = amounts
	burst.net = burst.net + diff
	ScheduleVendorBurst(burst)
end

local function ClearRepairTracking()
	repairAttempt, repairCandidate, confirmedRepair, repairObservation = nil, nil, nil, nil
end

local function PruneRepairTracking(now)
	if repairAttempt and now > repairAttempt.expires then repairAttempt = nil end
	if repairCandidate and now > repairCandidate.expires then repairCandidate = nil end
	if confirmedRepair and now > confirmedRepair.expires then confirmedRepair = nil end
	if repairObservation and now > repairObservation.expires then repairObservation = nil end
end

local function RepairAmountMatches(amount, vendorContext)
	if repairAttempt and repairAttempt.quote > 0 and amount == repairAttempt.quote then return true end
	if confirmedRepair then
		if amount == confirmedRepair.amount then return true end
		-- A guild-funded request may leave only part of the repair bill to
		-- the player. Require a confirmed reduction in the repair quote.
		if repairAttempt and repairAttempt.guild and amount < confirmedRepair.amount then return true end
	end
	-- An explicit RepairAllItems call during vendor opening can finish
	-- before either our MERCHANT_SHOW handler or the post-hook can read
	-- the original quote. Match only an actual debit in that vendor
	-- interaction; never invent spending from the zero quote.
	if vendorContext and repairAttempt and repairAttempt.opening then
		return repairAttempt.quote == 0 or (repairAttempt.guild and amount < repairAttempt.quote)
	end
	return false
end

local function DeferredRepairMatch(amount)
	-- Quote-less opening matches and guild requests are provisional until
	-- merchant purchase/buyback post-hooks have had a chance to run.
	return repairAttempt and (repairAttempt.guild or
		(repairAttempt.opening and (repairAttempt.quote == 0 or amount ~= repairAttempt.quote)))
end

local function ReclassifyRepairCandidate()
	local candidate = repairCandidate
	if not candidate or candidate.day ~= date("%Y-%m-%d") or not RepairAmountMatches(candidate.amount, candidate.vendorContext) then return end
	local function settle()
		PruneRepairTracking(GetTime())
		if repairCandidate ~= candidate or candidate.day ~= date("%Y-%m-%d") or not RepairAmountMatches(candidate.amount, candidate.vendorContext) then return end
		SC.ReclassifyRepair(candidate.amount, candidate.mode)
		local burst = candidate.burst
		if burst and burst == vendorBurst and burst.raw[candidate.mode] then
			local src = burst.raw[candidate.mode]
			local dst = burst.raw.REPAIRS or {In = 0, Out = 0}
			local moved = math.min(src.Out, candidate.amount)
			src.Out = src.Out - moved
			dst.Out = dst.Out + moved
			burst.raw.REPAIRS = dst
		end
		ClearRepairTracking()
	end
	if DeferredRepairMatch(candidate.amount) then
		-- Let any merchant-purchase post-hook invalidate the candidate before
		-- moving money from Merchants. Fully guild-funded repairs have no debit.
		if not candidate.scheduled then
			candidate.scheduled = true
			C_Timer.After(0, settle)
		end
	else
		settle()
	end
end

local function ObserveRepairQuote()
	if not SC.could_repair then return end
	local now = GetTime()
	PruneRepairTracking(now)
	local cost = tonumber((GetRepairAllCost())) or 0
	local previous = SC.repair_cost or 0
	local decrease = previous - cost
	SC.repair_cost = cost
	if decrease <= 0 then return end
	if repairPurchaseUntil and now <= repairPurchaseUntil and not repairAttempt then
		repairObservation = nil
		return
	end
	repairObservation = {amount = decrease, previous = previous, expires = now + 0.5}
	-- MERCHANT_UPDATE can arrive before UPDATE_INVENTORY_DURABILITY; either
	-- can expose the reduced quote. Do not discard it by refreshing the baseline.
	if repairAttempt or (InRepairMode and InRepairMode()) or (repairCandidate and repairCandidate.inRepairMode) then
		local amount = decrease + (confirmedRepair and confirmedRepair.amount or 0)
		confirmedRepair = {amount = amount, expires = now + REPAIR_TIMEOUT}
		if vendorBurst and vendorBurst.repair then vendorBurst.repair.confirmed = amount end
		ReclassifyRepairCandidate()
	end
end

local function OnRepairAll(guildBankRepair)
	if not worldActive or not SC.got_name or not SC.data then return end
	local now = GetTime()
	PruneRepairTracking(now)
	local canRepair = SC.could_repair or (CanMerchantRepair and CanMerchantRepair())
	local justClosed = repairClosedAt and now - repairClosedAt <= REPAIR_OPENING_WINDOW
	if not canRepair and not justClosed then return end
	local early = not SC.could_repair and canRepair
	local opening = early or (repairOpenedAt and now - repairOpenedAt <= REPAIR_OPENING_WINDOW)
	local current = canRepair and (tonumber((GetRepairAllCost())) or 0) or 0
	-- The cached quote belongs to the previous vendor until our handler
	-- runs for this vendor. Do not match that stale price against auto-repair.
	local quote = math.max(current, (not early and SC.repair_cost) or 0)
	local observed = not early and repairObservation or nil
	if observed then quote = math.max(quote, observed.previous) end
	local guild = guildBankRepair == true or guildBankRepair == 1
	if repairCandidate and now - repairCandidate.observedAt > REPAIR_OPENING_WINDOW then repairCandidate = nil end
	repairAttempt = {quote = quote, guild = guild, expires = now + REPAIR_TIMEOUT, early = early, opening = opening}
	repairPurchaseUntil = nil
	confirmedRepair = observed and {amount = observed.amount, expires = now + REPAIR_TIMEOUT} or nil
	repairObservation = nil
	local burst = GetVendorBurst(early)
	burst.repair = {quote = quote, guild = guild, opening = opening, confirmed = observed and observed.amount}
	ScheduleVendorBurst(burst)
	-- A prior debit may already have been recorded before this post-hook.
	ReclassifyRepairCandidate()
end

local function OnMerchantPurchase()
	-- A buy/buyback action is not a repair, even if its price equals a
	-- recent guild repair quote. Secure post-hooks work with vendor addons.
	ClearRepairTracking()
	vendorBurst = nil -- a purchase makes sale/repair net attribution ambiguous
	repairPurchaseUntil = GetTime() + REPAIR_TIMEOUT
end

function SC.ClearData()
	pendingLoot, recentLootMoney = {}, {}
--
-- Clear all data all modes
--
	for player, record in pairs(Accountant_SaveData) do
	if IsCharacter(record) then
	for key,value in next,SC.data do
		if Accountant_SaveData[player]["data"][key] == nil then
			Accountant_SaveData[player]["data"][key] = {}
		end
		for modekey,mode in next,SC.log_modes do
			Accountant_SaveData[player]["data"][key][mode] = {In=0,Out=0}
			SC.data[key][mode]  = {In=0,Out=0}
		end
	end
	end
	end
	SC.ScheduleRefresh()
end

function SC.UtilToonDropDownList (realm)
--
-- Initialize the toon dropdown
--
	local faction = ""
	local strtmp = ""
	local toon_table = {}
	for player, record in pairs(Accountant_SaveData) do
		if IsCharacter(record) and CharacterRealm(player) then
		if realm then
			strtmp = player
		else
			local str_pos = strfind(player, SC.DIVIDER)
			strtmp = strsub(player, str_pos+1) -- remove the realm and dash
		end
			table.insert(toon_table, strtmp)
--DEFAULT_CHAT_FRAME:AddMessage("Acc ToonDropDownList- "..(strtmp or "?").." .. " ..(player or "?"))
		end
	end
	if realm then table.sort(toon_table, CompareCharacters) else table.sort(toon_table) end

	SC.AllToons = toon_table
	return toon_table
end

function SC.ToonDelete (toon_value)
--
-- Remove the data of the selected toon
--
	local pop_str = ""

	for i = 1, #SC.AllToons do
		if i == toon_value then
			if SC.AllToons[i] == SC.player then
				DEFAULT_CHAT_FRAME:AddMessage(L["Accountant: You can not remove yourself!"])
			else
				pop_str = SC.AllToons[i]
				-- delete the data
				Accountant_SaveData[SC.AllToons[i]] = nil;
				-- remove the toon from the options dropdown
				table.remove(SC.AllToons, i)
				SC.CharDropDown_Setup()
				SC.ScheduleRefresh()
				DEFAULT_CHAT_FRAME:AddMessage(L["Accountant: Remove of "]
					..(pop_str or "?").." "..L["complete"])
			end
		end
	end
end

function SC.ToonShow()
--
-- Show all the toons in the array.
--
	for i = 1, #SC.AllToons do
		SC.Print("Name: '"..(SC.AllToons[i] or "?").."'")
	end
end

function SC.ToonMerge (from, to)
--
-- Merge the data of the selected toons
--
	if not IsCharacter(Accountant_SaveData[from]) or not IsCharacter(Accountant_SaveData[to]) then return end
	SC.RollPeriods()
	if from == to then
		DEFAULT_CHAT_FRAME:AddMessage(L["Accountant: Can not merge a character to itself!!"])
	else
		for key,value in next,SC.data do
			for modekey,mode in next,SC.log_modes do
				if Accountant_SaveData[to]["data"][key][mode] == nil then
					Accountant_SaveData[to]["data"][key][mode] = {In=0,Out=0};
				end
				Accountant_SaveData[to]["data"][key][mode].In  =
					(tonumber(Accountant_SaveData[to]["data"][key][mode].In) or 0)
				+	(tonumber(Accountant_SaveData[from]["data"][key][mode].In) or 0)
				Accountant_SaveData[to]["data"][key][mode].Out =
					(tonumber(Accountant_SaveData[to]["data"][key][mode].Out) or 0)
				+	(tonumber(Accountant_SaveData[from]["data"][key][mode].Out) or 0)
			end
		end
		Accountant_SaveData[to]["options"]["totalcash"]  =
			(tonumber(Accountant_SaveData[to]["options"]["totalcash"]) or 0)
		+	(tonumber(Accountant_SaveData[from]["options"]["totalcash"]) or 0)

		if to == SC.player then
			-- Reload the data for this toon
			SC.RollPeriods(true)
		end
		SC.ScheduleRefresh()
		DEFAULT_CHAT_FRAME:AddMessage(L["Accountant: Merge Character of "]
			..(from or "?").." "..L["to"].." "..(to or "?").." "..L["complete"])
	end
end

--[[ AccountantButton.lua

	Declare the minimap button routines for Accountant
]]

function SC.Button_makename()
--
-- Create the name so the right data can be looked up.
--
	local acc_realm = GetRealmName():gsub('-',"");
	local acc_name = acc_realm..SC.DIVIDER..UnitName("player");
	return acc_name;
end

function SC.SetMinimapVisible(value)
	local show = not not value
	SC.db.profile.minimap.hide = not show
	Accountant_SaveData[SC.Button_makename()].options.showbutton = show
	if show then icon:Show("Accountant") else icon:Hide("Accountant") end
end

function SC.Button_Toggle()
	SC.SetMinimapVisible(SC.db.profile.minimap.hide)
end

function SC.Button_ToggleTotal()
	if Accountant_SaveData[SC.Button_makename()]["options"].showbuttontotal then
		Accountant_SaveData[SC.Button_makename()]["options"].showbuttontotal = false;
	else
		Accountant_SaveData[SC.Button_makename()]["options"].showbuttontotal = true;
	end
	SC:LDB_Update()
end
--[[ AccountantButton.lua end
]]

--[[ AccountantOptions.lua begin
]]
-- General preferences. The Accountant root category is the General page.
local acc_main_options = {
	name = L["General"],
	type = "group",
	args = {
		confgendesc = {
			order = 1, type = "description",
			name = L["Accountant allows you to track where your gold is going."],
			cmdHidden = true,
		},
		confcoinicons = {
			name = L["Use coin icons"],
			order = 2, type = "toggle", width = "full",
			get = function() return Accountant_SaveData[SC.player].options.coinicons ~= false end,
			set = function(_, value)
				Accountant_SaveData[SC.player].options.coinicons = value
				SC.RefreshCacheCurrency()
				if AccountantFrame:IsVisible() then SC.ShowValues(true) end
				SC:LDB_Update()
			end,
		},
		conflockwindow = {
			name = L["Lock window position"],
			order = 3, type = "toggle", width = "full",
			get = function() return Accountant_SaveData[SC.player].options.lockwindow == true end,
			set = function(_, value)
				Accountant_SaveData[SC.player].options.lockwindow = value
				SC.SaveWindowPosition()
			end,
		},
		confloginmessage = {
			name = L["Hide login message"],
			order = 4, type = "toggle", width = "full",
			get = function() return Accountant_SaveData[SC.player].options.hidelogin == true end,
			set = function(_, value) Accountant_SaveData[SC.player].options.hidelogin = value end,
		},
		confinfodesc = {
			name = L["About"],
			order = 50, type = "group", inline = true,
			args = {
				confversiondesc = {
					order = 1, type = "description",
					name = SC.GREEN_COLOR.."Version: "..SC.GOLD_COLOR..SC.Version,
					cmdHidden = true,
				},
				confauthordesc = {
					order = 2, type = "description",
					name = SC.GREEN_COLOR.."Author: "..SC.GOLD_COLOR..SC.AUTHOR,
					cmdHidden = true,
				},
				concreditdesc = {
					order = 3, type = "description",
					name = SC.GREEN_COLOR.."Credits: "..SC.GOLD_COLOR..SC.CREDAUTHOR,
					cmdHidden = true,
				},
			},
		},
		confsupport = {
			name = L["Support"],
			order = 60, type = "group", inline = true,
			args = {
				confsupportdesc = {
					order = 1, type = "description", width = "full",
					name = L["Support instructions"],
					cmdHidden = true,
				},
				confsupporturl = {
					order = 2, type = "input", width = "full",
					name = L["GitHub issues URL"],
					get = function() return "https://github.com/tfmonk/Accountant/issues" end,
					-- This field is copyable, not a saved preference.
					set = function() end,
					cmdHidden = true,
				},
			},
		},
	},
}

-- The visible reporting order matches the ledger tabs, but the legacy
-- saved period IDs are unchanged (Total=4, Month=5, Year=6).
local reportingOrder = {1, 2, 3, 5, 6, 4}
local acc_options_minimap = {
	name = L["Minimap & Data Broker"],
	type = "group",
	args = {
		display = {
			name = L["Display preferences"], order = 1, type = "group", inline = true,
			args = {
				toggleminimapbutton = {
					name = L["Display minimap button"],
					desc = L["Display the minimap button"],
					order = 1, type = "toggle", width = "full",
					get = function() return Accountant_SaveData[SC.player].options.showbutton end,
					set = function(_, value) SC.SetMinimapVisible(value) end,
				},
				confshowtotal = {
					name = L["Show total gold on broker"],
					order = 2, type = "toggle", width = "full",
					get = function() return Accountant_SaveData[SC.player].options.showtotal == true end,
					set = function(_, value)
						Accountant_SaveData[SC.player].options.showtotal = value
						SC:LDB_Update()
					end,
				},
				confshowbrokerprofit = {
					name = L["Show profit/loss on broker"],
					desc = L["Show profit/loss for the selected period on the broker display."],
					order = 3, type = "toggle", width = "full",
					get = function() return Accountant_SaveData[SC.player].options.showbrokerprofit ~= false end,
					set = function(_, value)
						Accountant_SaveData[SC.player].options.showbrokerprofit = value
						SC:LDB_Update()
					end,
				},
				toggleminimapbuttonSelect = {
					name = L["Reporting period"],
					desc = L["Select the profit/loss period for the broker and minimap tooltip."],
					order = 4, type = "select", width = "full",
					get = function()
						return SC.TableContainsValue(reportingOrder, Accountant_SaveData[SC.player].options.showbuttontotalselect) or 1
					end,
					set = function(_, value)
						local period = reportingOrder[value]
						if not period then return end
						for _, record in pairs(Accountant_SaveData) do
							if IsCharacter(record) then record.options.showbuttontotalselect = period end
						end
						SC:LDB_Update()
					end,
					values = function()
						return {L["Session"], L["Day"], L["Week"], L["Month"], L["Year"], L["Total"]}
					end,
				},
				periodnote = {
					order = 5, type = "description",
					name = L["Select the profit/loss period for the broker and minimap tooltip."],
				},
				confbrokergold = {
					name = L["Gold only on broker"],
					order = 6, type = "toggle", width = "full",
					get = function() return Accountant_SaveData[SC.player].options.brokergoldonly == true end,
					set = function(_, value)
						Accountant_SaveData[SC.player].options.brokergoldonly = value
						SC:LDB_Update()
					end,
				},
				toggleminimapbuttonmoney = {
					name = L["Show profit/loss in minimap tooltip"],
					desc = L["Displays the above selected net profit/loss on the minimap button"],
					order = 7, type = "toggle", width = "full",
					get = function() return Accountant_SaveData[SC.player].options.showbuttontotal == true end,
					set = function(_, value)
						Accountant_SaveData[SC.player].options.showbuttontotal = value
						SC:LDB_Update()
					end,
				},
			},
		},
	},
}

-- Dropdowns retain their realm-then-name order. Keep selected legacy keys,
-- rather than positions that could shift after deleting a different character.
local removeCharacter, mergeFrom, mergeTo
local function CharacterIndex(player)
	return SC.TableContainsValue(SC.AllToons, player)
end
local function CanRemoveCharacter(player)
	return player ~= SC.player and IsCharacter(Accountant_SaveData[player])
end
local function CanMergeCharacters(from, to)
	return from ~= to and IsCharacter(Accountant_SaveData[from]) and IsCharacter(Accountant_SaveData[to])
end
local function RefreshCharacterOptions()
	local registry = LibStub("AceConfigRegistry-3.0", true)
	if registry then registry:NotifyChange("Accountant Characters") end
end

-- Management selections are deliberately temporary, never defaults.
local function ResetCharacterSelections()
	local hadSelection = removeCharacter ~= nil or mergeFrom ~= nil or mergeTo ~= nil
	removeCharacter, mergeFrom, mergeTo = nil, nil, nil
	return hadSelection
end

local acc_options_characters = {
	name = L["Characters"],
	type = "group",
	args = {
		display = {
			name = L["Display preferences"], order = 1, type = "group", inline = true,
			args = {
				confallrealms = {
					name = L["Show all realms"],
					desc = L["Include saved characters from every realm, not just connected realms."],
					order = 1, type = "toggle", width = "full",
					get = function() return SC.ShowAllRealms == true end,
					set = function(_, value) SC.SetAllRealms(value) end,
				},
				confrealmfirst = {
					name = L["Show realm before character name"],
					desc = L["Display Realm-Name instead of Name-Realm. Characters are still sorted by realm, then name."],
					order = 2, type = "toggle", width = "full",
					get = function() return SC.IsRealmFirst() end,
					set = function(_, value) SC.SetRealmFirst(value) end,
				},
			},
		},
		remove = {
			name = L["Remove Character"], order = 2, type = "group", inline = true,
			args = {
				notice = {
					order = 1, type = "description",
					name = L["Remove saved data for a character you no longer want to track. Back up your Accountant data first."],
				},
				deltoonlist = {
					order = 2, type = "select", width = "full", name = L["Character"],
					desc = L["Remove Accountant data for the selected character"],
					get = function() return CharacterIndex(removeCharacter) end,
					set = function(_, value) removeCharacter = SC.AllToons[value] end,
					values = function() return SC.CharacterOptionLabels() end,
				},
				deltoon = {
					order = 3, type = "execute", name = L["Remove Character"],
					disabled = function() return not CanRemoveCharacter(removeCharacter) end,
					func = function()
						if CanRemoveCharacter(removeCharacter) then
							local player = removeCharacter
							ResetCharacterSelections()
							RefreshCharacterOptions()
							StaticPopup_Show("ACCOUNTANT_REMOVE_CHARACTER", SC.CharacterLabel(player), nil, player)
						end
					end,
				},
				delnotes = {
					order = 4, type = "description",
					name = L["This will remove the Accountant data for the selected character. You must exit the game or log into another character to save the changes."],
				},
			},
		},
		merge = {
			name = L["Merge Character"], order = 3, type = "group", inline = true,
			args = {
				notice = {
					order = 1, type = "description",
					name = L["Merge adds the source character's saved totals to the destination. The source is not removed automatically. Back up your data first."],
				},
				mergetoonfromlist = {
					order = 2, type = "select", width = "full", name = L["From:"],
					desc = L["Merge Accountant data from this character"],
					get = function() return CharacterIndex(mergeFrom) end,
					set = function(_, value) mergeFrom = SC.AllToons[value] end,
					values = function() return SC.CharacterOptionLabels() end,
				},
				mergetoontolist = {
					order = 3, type = "select", width = "full", name = L["To:"],
					desc = L["Merge Accountant data to the selected character"],
					get = function() return CharacterIndex(mergeTo) end,
					set = function(_, value) mergeTo = SC.AllToons[value] end,
					values = function() return SC.CharacterOptionLabels() end,
				},
				mergetoon = {
					order = 4, type = "execute", name = L["Merge Character"],
					disabled = function() return not CanMergeCharacters(mergeFrom, mergeTo) end,
					func = function()
						if CanMergeCharacters(mergeFrom, mergeTo) then
							local selection = {from = mergeFrom, to = mergeTo}
							ResetCharacterSelections()
							RefreshCharacterOptions()
							StaticPopup_Show("ACCOUNTANT_MERGE_CHARACTERS", SC.CharacterLabel(selection.from),
								SC.CharacterLabel(selection.to), selection)
						end
					end,
				},
			},
		},
	},
}

-- Native confirmations capture the exact character keys when the action
-- is requested. The underlying merge/remove behavior is unchanged.
function SC.SetupCharacterConfirmations()
	StaticPopupDialogs["ACCOUNTANT_REMOVE_CHARACTER"] = {
		text = L["Remove all saved Accountant data for %s? This cannot be undone."],
		button1 = L["Yes"], button2 = L["No"], timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true,
		OnAccept = function(_, player)
			if CanRemoveCharacter(player) then
				local index = CharacterIndex(player)
				if index then SC.ToonDelete(index) end
			end
			ResetCharacterSelections()
			RefreshCharacterOptions()
		end,
		OnCancel = function()
			if ResetCharacterSelections() then RefreshCharacterOptions() end
		end,
	}
	StaticPopupDialogs["ACCOUNTANT_MERGE_CHARACTERS"] = {
		text = L["Merge Accountant data from %s into %s? The source character is retained."],
		button1 = L["Yes"], button2 = L["No"], timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true,
		OnAccept = function(_, selection)
			if type(selection) == "table" and CanMergeCharacters(selection.from, selection.to) then
				SC.ToonMerge(selection.from, selection.to)
			end
			ResetCharacterSelections()
			RefreshCharacterOptions()
		end,
		OnCancel = function()
			if ResetCharacterSelections() then RefreshCharacterOptions() end
		end,
	}
end

local acc_options_reporting = {
	name = L["Data & Reporting"],
	type = "group",
	args = {
		reporting = {
			name = L["Reporting"], order = 1, type = "group", inline = true,
			args = {
				weekstartselect = {
					name = L["Start of Week"],
					desc = L["Change the day of the week that accountant uses. This resets the start of week totals."],
					order = 1, type = "select", width = "full",
					get = function() return Accountant_SaveData[SC.player].options.weekstart end,
					set = function(_, value)
						if Accountant_SaveData[SC.player].options.weekstart == value then return end
						DEFAULT_CHAT_FRAME:AddMessage(L["Accountant: Change to week day "]..(value or "?").." "..L["complete"])
						for _, record in pairs(Accountant_SaveData) do
							if IsCharacter(record) then record.options.weekstart = value end
						end
						SC.WeekStartReset()
					end,
					values = function()
						return {L["Sunday"], L["Monday"], L["Tuesday"], L["Wednesday"], L["Thursday"], L["Friday"], L["Saturday"]}
					end,
				},
				weeknote = {
					order = 2, type = "description",
					name = L["Change the day of the week that accountant uses. This resets the start of week totals."],
				},
				dateformatselect = {
					name = L["Date format"],
					desc = L["Choose how dates are displayed. Saved dates and exports use ISO format and are not affected."],
					order = 3, type = "select", width = "full",
					get = function() return SC.GetDateDisplayFormat() end,
					set = function(_, value) SC.SetDateDisplayFormat(value) end,
					values = {"YYYY-MM-DD (ISO)", "DD/MM/YYYY", "MM/DD/YYYY"},
				},
				dateformatnote = {
					order = 4, type = "description",
					name = L["Choose how dates are displayed. Saved dates and exports use ISO format and are not affected."],
				},
				confexport = {
					name = L["Export saved totals"], order = 5, type = "execute", width = "full",
					func = function() SC.ShowExport() end,
				},
			},
		},
		reset = {
			name = L["Clear Data"], order = 2, type = "group", inline = true,
			args = {
				confdesc = {
					order = 1, type = "description",
					name = L["Clear the Accountant data for all characters"],
				},
				reset = {
					order = 2, type = "execute", width = "full",
					name = L["Clear all data"],
					desc = L["Clear data for all realms"],
					func = function() StaticPopup_Show("ACCOUNTANT_RESET") end,
				},
			},
		},
	},
}

-- Exactly four pages: the root General page and three subcategories.
function SC.InitOptions()
	SC.UtilToonDropDownList(true)
	SC.SetupCharacterConfirmations()

	AceConfig:RegisterOptionsTable("Accountant Main", acc_main_options)
	AceConfig:RegisterOptionsTable("Accountant Minimap", acc_options_minimap)
	AceConfig:RegisterOptionsTable("Accountant Characters", acc_options_characters)
	AceConfig:RegisterOptionsTable("Accountant Data Reporting", acc_options_reporting)
	SC.OptionsFrame, SC.OptionsCategoryID = AceConfigDialog:AddToBlizOptions("Accountant Main", L["Accountant"])
	AceConfigDialog:AddToBlizOptions("Accountant Minimap", L["Minimap & Data Broker"], L["Accountant"])
	local charactersFrame = AceConfigDialog:AddToBlizOptions("Accountant Characters", L["Characters"], L["Accountant"])
	-- Also reset when using Blizzard's Settings panel directly or switching pages.
	charactersFrame:HookScript("OnHide", function()
		ResetCharacterSelections()
	end)
	charactersFrame:HookScript("OnShow", function()
		if ResetCharacterSelections() then RefreshCharacterOptions() end
	end)
	AceConfigDialog:AddToBlizOptions("Accountant Data Reporting", L["Data & Reporting"], L["Accountant"])
end

-- Open the registered General settings page from any of the addon shortcuts.
function SC.OpenSettings()
	local categoryID = SC.OptionsCategoryID
	-- Older AceConfig versions may not return the Blizzard category ID.
	if not categoryID then
		for _, category in ipairs(SettingsPanel:GetAllCategories()) do
			if category:GetName() == L["Accountant"] then
				categoryID = category:GetID()
				break
			end
		end
	end
	if categoryID then
		if ResetCharacterSelections() then RefreshCharacterOptions() end
		-- The ledger has HIGH frame strata and could cover the settings panel.
		AccountantFrame:Hide()
		Settings.OpenToCategory(categoryID)
	end
end

function SC.SettingsButton_OnEnter(button)
	GameTooltip:SetOwner(button, "ANCHOR_TOP")
	GameTooltip:SetText(L["Open Accountant settings"])
	GameTooltip:Show()
end

--[[ AccountantOptions.lua end
--]]

AddonCompartmentFrame:RegisterAddon({
	text = "Accountant",
	icon = "Interface/AddOns/Accountant/Artwork/AccountantButton.blp",
	notCheckable = true,
	func = function(_, menuInputData, _)
		if menuInputData.buttonName == "LeftButton" then
			SC.LeftButton_OnClick()
		elseif menuInputData.buttonName == "RightButton" then
			SC.OpenSettings()
		end
	end
})

--[[ Data Broker section begin
]]

local brokerCash = 0
SC.LDBIcon = LibStub("LibDataBroker-1.1", true) and LibStub("LibDBIcon-1.0", true)
	local AccountantLauncher = LibStub("LibDataBroker-1.1", true):NewDataObject("Accountant", {
		type = "data source",
		text = "Accountant",
		icon = SC.artwork_path.."AccountantButton.blp",
		OnClick = function(_, button) -- fires when a user clicks on the minimap icon
			if button == "LeftButton" then
				SC.LeftButton_OnClick()
			elseif button == "RightButton" then
				SC.OpenSettings()
			end
		end,
		OnTooltipShow = function(tt) -- tooltip that shows when you hover over the minimap icon
			local cs = "|cffffffcc"
			local ce = "|r"
			local options = Accountant_SaveData and Accountant_SaveData[SC.player] and Accountant_SaveData[SC.player].options
			if options and options.showbuttontotal then
				local mode = SC.log_modes[options.showbuttontotalselect] or "Session"
				tt:AddLine("Accountant "..SC.Version.." : "..L[mode]..": "..SC.NiceCash(brokerCash, true, true, true))
			else
				tt:AddLine("Accountant "..SC.Version)
			end
			tt:AddLine(format(L["%sLeft-Click%s to open the main window"], cs, ce))
			tt:AddLine(format(L["%sRight-Click%s to open the config window"], cs, ce))
			tt:AddLine(format(L["%sDrag%s to move this button"], cs, ce))
		end,
	})

		function SC.LeftButton_OnClick()
			if not SC.got_name or not SC.data then return end
			if AccountantFrame:IsShown() then
				AccountantFrame:Hide()
			else
				AccountantFrame:Show()
			end
		end

		BINDING_HEADER_ACCOUNTANT = L["Accountant"]
		BINDING_NAME_ACCOUNTANTTOG = L["Toggle Accountant"]

		function SC:OnInitialize()
			SC.db = LibStub("AceDB-3.0"):New("Accountant_MinimapDB", {
	      profile = {
		      minimap = {
			       hide = false,
		         },
       	},
     })

		SC.LDBIcon:Register("Accountant", AccountantLauncher, SC.db.profile.minimap)
		SC:RegisterChatCommand("acc", "AccountantMinimapToggle")
		SC:RegisterChatCommand("accountant", "AccountantMinimapToggle")
	end

	function SC:AccountantMinimapToggle(msg)
		if msg == "export" then SC.ShowExport() else SC.LeftButton_OnClick() end
	end

function SC:LDB_Update()
	if not SC.data or not Accountant_SaveData or not Accountant_SaveData[SC.player] then return end
	SC.RollPeriods()
	local options = Accountant_SaveData[SC.player].options
	local modeIndex = options.showbuttontotalselect or 1
	local mode = SC.log_modes[modeIndex] or "Session"
	local allCharacters = SC.current_tab == 5
	local parts = {}
	if options.showtotal then
		local total = allCharacters and SC.GetCashForAllToons(false) or SC.GetCashForToons()
		table.insert(parts, (SC.NiceCash(total, true, true, true)))
	end
	if options.showbrokerprofit ~= false or options.showbuttontotal then
		local totalIn, totalOut = SC.GetDetailForToons(mode, false, allCharacters)
		brokerCash = totalIn - totalOut
	end
	if options.showbrokerprofit ~= false then
		table.insert(parts, "|cFFF5B800"..(SC.log_modes_short[modeIndex] or SC.log_modes_short[1])
			..FONT_COLOR_CODE_CLOSE.." "..SC.NiceCash(brokerCash, true, true, true))
	end
	AccountantLauncher.text = #parts > 0 and table.concat(parts, " : ") or L["Accountant"]
end

-- A single refresh is sufficient for a burst of events, whether the window is visible or not.
function SC.ScheduleRefresh()
	if refreshPending then return end
	refreshPending = true
	C_Timer.After(0.1, function()
		refreshPending = false
		if not worldActive or not SC.got_name or not SC.data then return end
		if AccountantFrame:IsVisible() then SC.ShowValues() end
		SC:LDB_Update()
	end)
end

function SC.LDB_OnTooltipShow(tooltip)
--
-- Display the Data Broker tooltip
-- A Data Broker display addon will use this routine
--
	tooltip = tooltip or GameTooltip
	local tt_str = ""
	local strtmp = ""
	if SC.show_toons == L["All Chars"] then
		strtmp = L["All Chars"]
	else
		strtmp = SC.CharacterLabel(SC.show_toons)
	end
	tt_str =
		GREEN_FONT_COLOR_CODE
		..strtmp
		.."\n"..FONT_COLOR_CODE_CLOSE
	tooltip:AddLine(tt_str)

	SC.LDB_GetTooltipDetail(tooltip)

	tt_str = " "
	tooltip:AddLine(tt_str)

	tt_str =
		GREEN_FONT_COLOR_CODE
		..L["Left-Click"]
		.." "..L["Toggle Accountant"]
		..FONT_COLOR_CODE_CLOSE;
	tooltip:AddLine(tt_str)
end

function SC.LDB_GetTooltipDetail(tooltip)
	local mode = SC.TabMode()
	if not mode then return end
	local _, _, rows = SC.GetDetailForToons(mode, false)
	for key in pairs(SC.data) do
		local row = rows[key]
		tooltip:AddDoubleLine("|cFFF5B800"..SC.data[key].Title..FONT_COLOR_CODE_CLOSE,
			SC.NiceCash(row.In - row.Out, true, true))
	end
end

--[[ Data Broker section end
]]

--[[ Accountant.lua begin
]]

function SC.RegisterEvents(self)
--
-- Register for all the events needed to track the flow of gold
--
	self:RegisterEvent("MERCHANT_SHOW");
	self:RegisterEvent("MERCHANT_CLOSED");
	self:RegisterEvent("MERCHANT_UPDATE");

	self:RegisterEvent("QUEST_COMPLETE");
	self:RegisterEvent("QUEST_FINISHED");

	self:RegisterEvent("LOOT_READY");
	self:RegisterEvent("LOOT_OPENED");
	self:RegisterEvent("CHAT_MSG_MONEY");
	self:RegisterEvent("LOOT_CLOSED");

	self:RegisterEvent("TAXIMAP_OPENED");
	self:RegisterEvent("TAXIMAP_CLOSED");

	self:RegisterEvent("TRADE_SHOW");
	self:RegisterEvent("TRADE_CLOSED");
	self:RegisterEvent("TRADE_ACCEPT_UPDATE");
	self:RegisterEvent("TRADE_REQUEST_CANCEL");

	self:RegisterEvent("MAIL_SHOW");
	self:RegisterEvent("MAIL_FAILED");
	self:RegisterEvent("MAIL_CLOSED");
--	self:RegisterEvent("MAIL_SEND_INFO_UPDATE");
--	self:RegisterEvent("MAIL_SEND_SUCCESS");

	self:RegisterEvent("TRAINER_SHOW");
	self:RegisterEvent("TRAINER_CLOSED");

	self:RegisterEvent("AUCTION_HOUSE_SHOW");
	self:RegisterEvent("AUCTION_HOUSE_CLOSED");

	self:RegisterEvent("CRAFTINGORDERS_SHOW_CUSTOMER");
	self:RegisterEvent("CRAFTINGORDERS_HIDE_CUSTOMER");
	self:RegisterEvent("CRAFTINGORDERS_FULFILL_ORDER_RESPONSE");

	self:RegisterEvent("BLACK_MARKET_OPEN");
	self:RegisterEvent("BLACK_MARKET_CLOSE");

	self:RegisterEvent("PLAYER_MONEY");
	self:RegisterEvent("ACCOUNT_MONEY");

	self:RegisterEvent("UNIT_NAME_UPDATE");
	self:RegisterEvent("PLAYER_ENTERING_WORLD");
	self:RegisterEvent("PLAYER_LEAVING_WORLD");

	self:RegisterEvent("UPDATE_INVENTORY_DURABILITY");

	--self:RegisterEvent("RESPEC_AZERITE_EMPOWERED_ITEM_OPENED"); --added to track reforging cost
	--self:RegisterEvent("AZERITE_EMPOWERED_ITEM_SELECTION_UPDATED");

	self:RegisterEvent("GARRISON_ARCHITECT_OPENED");
	self:RegisterEvent("GARRISON_ARCHITECT_CLOSED");

	self:RegisterEvent("GARRISON_MISSION_NPC_OPENED");
	self:RegisterEvent("GARRISON_MISSION_NPC_CLOSED");

	self:RegisterEvent("GARRISON_SHIPYARD_NPC_OPENED");
	self:RegisterEvent("GARRISON_SHIPYARD_NPC_CLOSED")

	self:RegisterEvent("TRANSMOGRIFY_OPEN");  -- added to track transmoggin cost
	self:RegisterEvent("TRANSMOGRIFY_CLOSE");

	self:RegisterEvent("BANKFRAME_CLOSED");
	self:RegisterEvent("BANKFRAME_OPENED");
	self:RegisterEvent('PLAYERBANKSLOTS_CHANGED');

	-- Observe collection APIs used by both Blizzard's mailbox and mail addons.
	if type(TakeInboxMoney) == "function" then
		hooksecurefunc("TakeInboxMoney", QueueMailCollection)
	end
	if type(AutoLootMailItem) == "function" then
		hooksecurefunc("AutoLootMailItem", QueueMailCollection)
	end

	if type(RepairAllItems) == "function" then
		hooksecurefunc("RepairAllItems", OnRepairAll)
	end
	if type(BuyMerchantItem) == "function" then
		hooksecurefunc("BuyMerchantItem", OnMerchantPurchase)
	end
	if type(BuybackItem) == "function" then
		hooksecurefunc("BuybackItem", OnMerchantPurchase)
	end
	if C_Container and type(C_Container.UseContainerItem) == "function" then
		hooksecurefunc(C_Container, "UseContainerItem", OnVendorContainerUse)
	end
	if C_MerchantFrame and type(C_MerchantFrame.SellAllJunkItems) == "function" then
		hooksecurefunc(C_MerchantFrame, "SellAllJunkItems", OnVendorSellAll)
	end

end

function SC.SetLabels()
	local totalGoldLabel = L["Total Gold"]..":"

	local tt_str = ""
	local tmpstr = ""
--
-- Create the various labels and headers for the Accountant frame
--
	-- For those that add / delete toons, clear the all rows.
	for i = 1, SC.MaxRows, 1 do
		local row = getglobal("AccountantFrameRow"..i)
		row.characterKey = nil
		row:EnableMouse(false)
		getglobal("AccountantFrameRow"..i.."Title"):SetText("");
		SC.SetTableCash(getglobal("AccountantFrameRow"..i.."In"), nil);
		SC.SetTableCash(getglobal("AccountantFrameRow"..i.."Out"), nil);
	end

--[[
	for i = 1, SC.AllCharsMaxRows, 1 do
		getglobal("AccountantFrameRow"..i.."Title"):SetText("");
		getglobal("AccountantFrameRow"..i.."In"):SetText("");
		getglobal("AccountantFrameRow"..i.."Out"):SetText("");
	end
]]
  AccountantFrameMoneyTotal:SetText("");
	AccountantFrameAllianceToggleButtonText:SetText(L["Alliance"]);
	AccountantFrameAllianceToggleButton:SetChecked(Accountant_SaveData[Accountant.player]["options"].showAlliance);
	AccountantFrameHordeToggleButtonText:SetText(L["Horde"]);
	AccountantFrameHordeToggleButton:SetChecked(Accountant_SaveData[Accountant.player]["options"].showHorde);
	AccountantFrameAllRealmsToggleButtonText:SetText(L["All Realms"])
	AccountantFrameAllRealmsToggleButton:SetChecked(SC.ShowAllRealms)
	local titleWidth = SC.current_tab == 5 and 205 or 140
	local amountWidth = SC.current_tab == 5 and 163 or 174
	local dateWidth = SC.current_tab == 5 and 120 or 174
	AccountantFrameSource:SetWidth(titleWidth)
	AccountantFrameIn:SetWidth(amountWidth)
	AccountantFrameOut:SetWidth(dateWidth)
	for i = 1, SC.MaxRows do
		getglobal("AccountantFrameRow"..i.."Title"):SetWidth(titleWidth)
		getglobal("AccountantFrameRow"..i.."In"):SetWidth(amountWidth)
		getglobal("AccountantFrameRow"..i.."Out"):SetWidth(dateWidth)
	end

	-- Set the header
	local header = getglobal("AccountantFrameTitleText");
	if ( header ) then
		header:SetText(L["Accountant"].." "..SC.Version);
	end

	if SC.current_tab == 5 then
		AccountantFrameCharacterPrevious:Show()
		AccountantFrameCharacterNext:Show()
		AccountantFrameCharacterPage:Show()
		AccountantFrameSource:SetText(L["Character"]);
		AccountantFrameIn:SetText(L["Money"]);
		AccountantFrameOut:SetText(L["Updated"]);
		AccountantFrameTotalIn:SetText("");
		AccountantFrameTotalOut:SetText("");
		AccountantFrameTotalWarband:SetText(L["Warband Bank"]..":");
		AccountantFrameTotalFlow:SetText("");
		SC.SetSummaryCash(AccountantFrameTotalInValue, nil)
		SC.SetSummaryCash(AccountantFrameTotalOutValue, nil)
		SC.SetSummaryCash(AccountantFrameTotalWarbandValue, nil)
		SC.SetSummaryCash(AccountantFrameTotalFlowValue, nil)
		AccountantFrameMoneyTotal:SetText(totalGoldLabel);
		--AccountantFrameResetButton:Hide();
		AccountantFrameCacheBox:Hide()
		AccountantFrameCacheAmount:Hide()

		Accountant_CharDropDown:Hide()
		Accountant_CharSearch:Hide()
		--AccountantScrollFrame:Show()
		return;
	end
	AccountantFrameCharacterPrevious:Hide()
	AccountantFrameCharacterNext:Hide()
	AccountantFrameCharacterPage:Hide()
	Accountant_CharDropDown:Show()
	Accountant_CharSearch:Show()
	--AccountantScrollFrame:Hide()

	AccountantFrameCacheBox:Show()
	AccountantFrameCacheAmount:Show()

	AccountantFrameMoneyTotal:SetText(totalGoldLabel);
	--AccountantFrameMoneyTotal:SetText("Total ".."("..id.."):");

	AccountantFrameSource:SetText(L["Source"]);
	AccountantFrameIn:SetText(L["Revenue"]);
	AccountantFrameOut:SetText(L["Expenditures"]);
	AccountantFrameTotalIn:SetText(L["Revenue"]..":");
	AccountantFrameTotalOut:SetText(L["Expenditures"]..":");
	AccountantFrameTotalWarband:SetText(L["Warband Bank"]..":");
	AccountantFrameTotalFlow:SetText(L["Net Profit / Loss"]..":");

	-- Row Labels (auto generate)
	local InPos = 1
	for key,value in next,SC.data do
		SC.data[key].InPos = InPos;
		getglobal("AccountantFrameRow"..InPos.."Title"):SetText(SC.data[key].Title);
		InPos = InPos + 1;
	end
end

-- The old IDs (1=Session, 4=Total, 5=All Chars) are deliberately
-- preserved. XML controls the visible order: Session Day Week Month Year Total All Chars.
function SC.SetupTabs()
	local labels = {"Session", "Day", "Week", "Total", "All Chars", "Month", "Year"}
	local backdrop = {
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
		insets = {left = 1, right = 1, top = 1, bottom = 1},
	}
	for id, label in ipairs(labels) do
		local tab = getglobal("AccountantFrameTab"..id)
		tab.Label:SetText(L[label])
		tab:SetBackdrop(backdrop)
	end
	SC.visualTab = nil
	SC.RefreshTabSelection()
end

function SC.RefreshTabSelection()
	if SC.visualTab == SC.current_tab then return end
	SC.visualTab = SC.current_tab
	for id = 1, 7 do
		local tab = getglobal("AccountantFrameTab"..id)
		if id == SC.current_tab then
			tab:SetBackdropColor(0.23, 0.16, 0.04, 1)
			tab:SetBackdropBorderColor(1, 0.78, 0.12, 1)
			tab.Label:SetTextColor(1, 1, 1)
		else
			tab:SetBackdropColor(0.08, 0.08, 0.08, 1)
			tab:SetBackdropBorderColor(0.36, 0.33, 0.26, 1)
			tab.Label:SetTextColor(1, 0.82, 0)
		end
	end
end

function SC.OnLoad()
--
-- Do all the setup needed on load of Accountant
--
	SC.Realm = GetRealmName():gsub('-',"");
	SC.Char = UnitName("player");
	SC.Faction = UnitFactionGroup("player")
	SC.RefreshConnectedRealms()
	SC.player = SC.Realm..SC.DIVIDER..SC.Char;
	SC.AllDropdown = L["All Chars"]

	-- default behaviour
	SC.show_toons = L["All Chars"]

	-- shamelessly print a load message to chat window

	-- Setup
	SC.LoadSavedData();
	SC.CharDropDown_Setup()
	SC.SetLabels();
	local position = Accountant_SaveData[SC.player].options.windowposition
	if type(position) == "table" and position.point and position.relativePoint
		and type(position.x) == "number" and type(position.y) == "number" then
		AccountantFrame:ClearAllPoints()
		AccountantFrame:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
	end

	-- Current Cash
	SC.current_money = GetMoney();
	SC.last_money = SC.current_money;

	-- Add myAddOns support
	if myAddOnsList then
		myAddOnsList.Accountant = {name = "Accountant",
		description = L["Tracks your revenues / expenditures"],
		version = SC.Version,
		frame = "AccountantFrame",
		optionsframe = "AccountantFrame"};
	end

	-- Create the confirm box to use if needed
	StaticPopupDialogs["ACCOUNTANT_RESET"] = {
		text = (L["Are you sure you want to reset the data? This can't be undone"]),
		button1 = (L["Yes"]),
		button2 = (L["No"]),
		OnAccept = function()
			SC.ClearData();
			DEFAULT_CHAT_FRAME:AddMessage(L["Accountant: Clear data complete"])
		end,
		showAlert = 1,
		timeout = 0,
		exclusive = 1,
		whileDead = 1,
		interruptCinematic = 1
	};

	SC.SetupTabs()

	SC.RefreshCacheCurrency()
	AccountantFrameCacheBox:SetText("Cache Box"..":") --;ACCLOC_NET..":");
	AccountantFrameCacheUpdate:SetText("Update")
	SC:LDB_Update()

	if(Accountant_SaveData[SC.Button_makename()]["options"].hidelogin) == false then
				 DEFAULT_CHAT_FRAME:AddMessage(
				 GREEN_FONT_COLOR_CODE.."Loaded Accountant "..SC.Version.." by "..FONT_COLOR_CODE_CLOSE
				 .."|cFFFFFF00"..SC.AUTHOR..FONT_COLOR_CODE_CLOSE.." for ".."'"..SC.player.."'"
	);
end
end

function SC.LoadSavedData() -- Load the account data of the character that is being played
	local first_time = nil

	SC.data = {};
	SC.data["LOOT"] = {Title = L["Loot"]};
	SC.data["MERCH"] = {Title = L["Merchants"]};
	SC.data["QUEST"] = {Title = L["Quest Rewards"]};
	SC.data["TRADE"] = {Title = L["Trade Window"]};
	SC.data["MAIL"] = {Title = L["Mail"]};
	SC.data["AH"] = {Title = L["Auction House"]};
	SC.data["CO"] = {Title = L["Crafting Orders"]};
	SC.data["TRAIN"] = {Title = L["Training Costs"]};
	SC.data["TAXI"] = {Title = L["Taxi Fares"]};
	SC.data["REPAIRS"] = {Title = L["Repair Costs"]};
	SC.data["OTHER"] = {Title = L["Unknown"]};
	SC.data["BMAH"] = {Title = L["Black Market"]};
	SC.data["TMG"] = {Title = L["Transmogrify"]};
	SC.data["BANK"] = {Title = L["Bank"]};
	--SC.data["RFRG"] = {Title = L["Azerite Reforging"]};
	SC.data["GARR"] = {Title = L["Garrison / Class Hall"]};
  --	SC.data["RFRG"] = {Title = ACCLOC_RFRG};	--Reforging was removed from the game
  --	SC.data["SYSTEM"] = {Title = ACCLOC_SYS};

	for key,value in next,SC.data do
		for modekey,mode in next,SC.log_modes do
			SC.data[key][mode] = {In=0,Out=0};
		end
	end

	Accountant_SaveData = Accountant_SaveData or {}
	local record = Accountant_SaveData[SC.player]
	first_time = not IsCharacter(record)
	if type(record) ~= "table" then
		record = {}
		Accountant_SaveData[SC.player] = record
	end
	if type(record.options) ~= "table" then record.options = {} end
	if type(record.data) ~= "table" then record.data = {} end
	local options = record.options
	local old_gold = tonumber(options.totalcash)
	local oldMonth, oldYear = options.monthdate, options.yeardate
	local defaults = {
		showbutton = true, showbuttontotal = false, showbuttontotalselect = 1,
		buttonpos = 0, weekstart = 1, date_format = 2, dateformat = 2,
		totalcash = 0, cachebox = 0, hidelogin = false, coinicons = true,
		showAlliance = true, showHorde = true, current_tab = 1,
		show_toons = SC.AllDropdown, showallrealms = false,
	}
	if not options.weekstart then
		for _, other in pairs(Accountant_SaveData) do
			if IsCharacter(other) and other.options.weekstart then
				options.weekstart = other.options.weekstart
				break
			end
		end
	end
	for key, value in pairs(defaults) do
		if options[key] == nil then options[key] = value end
	end
	options.version = SC.Version
	options.faction = SC.Faction
	SC.ShowAlliance, SC.ShowHorde = options.showAlliance, options.showHorde
	SC.ShowAllRealms = options.showallrealms
	SC.current_tab = tonumber(options.current_tab) or 1
	if SC.current_tab < 1 or SC.current_tab > 7 or SC.current_tab % 1 ~= 0 then SC.current_tab = 1 end
	SC.show_toons = options.show_toons
	SC.characterPage = 1

	-- Upgrade every saved character, including characters that have not logged in recently.
	-- Only existing period totals are carried forward; no invented historical month/year data.
	SC.RollPeriods(true, lastPeriodDay == nil)
	if not first_time and old_gold then
		SC.UpdateOther(old_gold, GetMoney(), oldMonth == options.monthdate, oldYear == options.yeardate)
	end
	options.totalcash = GetMoney()
	options.lastseen = options.date
	SC.ToonDropDownList()
	if SC.show_toons ~= SC.AllDropdown and not SC.CharacterVisible(SC.show_toons, Accountant_SaveData[SC.show_toons], false) then
		SC.show_toons = SC.AllDropdown
	end
end

-- ISO 8601 is the durable representation; previous numeric markers were
-- MM/DD/YY (WoW was launched in 2004). Never infer a date from an ambiguous
-- textual legacy marker or from the user's display preference.
local function NormalizeDate(marker)
	if type(marker) ~= "string" then return nil end
	local year, month, day = marker:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
	if not year then
		month, day, year = marker:match("^(%d%d)/(%d%d)/(%d%d)$")
		if not year then return nil end
		year = 2000 + tonumber(year)
	end
	year, month, day = tonumber(year), tonumber(month), tonumber(day)
	if month < 1 or month > 12 or day < 1 or year < 1 then return nil end
	local leap = year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)
	local days = ({31, leap and 29 or 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31})[month]
	if day > days then return nil end
	return string.format("%04d-%02d-%02d", year, month, day)
end

function SC.GetDateDisplayFormat()
	local value = type(Accountant_Options) == "table" and Accountant_Options.dateDisplayFormat
	if value == 2 or value == 3 then return value end
	return 1
end

function SC.SetDateDisplayFormat(value)
	if value ~= 1 and value ~= 2 and value ~= 3 then return end
	if type(Accountant_Options) ~= "table" then Accountant_Options = {} end
	Accountant_Options.dateDisplayFormat = value
	if SC.data and AccountantFrame:IsVisible() then SC.ShowValues() end
end

function SC.FormatDate(marker)
	local iso = NormalizeDate(marker)
	if not iso then return "" end
	local year, month, day = iso:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
	local formatIndex = SC.GetDateDisplayFormat()
	if formatIndex == 2 then return day.."/"..month.."/"..year end
	if formatIndex == 3 then return month.."/"..day.."/"..year end
	return iso
end

-- Legacy versions truncated date() and date(nil, weekStart) to eight characters.
-- On clients returning a textual date this stored "Wed Dec ", with no date/year.
local function IsLegacyPeriodMarker(marker)
	return type(marker) == "string" and marker ~= "" and not NormalizeDate(marker)
end

local function PeriodMatches(marker, current, stamp)
	if marker == nil or NormalizeDate(marker) == current then return true end
	if not IsLegacyPeriodMarker(marker) then return false end
	-- Match the old client's available precision exactly. This is necessarily
	-- best-effort: a truncated marker cannot distinguish weeks in the same month.
	return marker == date("%a %b ", stamp) or marker == strsub(date(nil, stamp), 1, 8)
end

local function ArchiveLegacyPeriods(record, todayKey)
	local options = record.options
	local legacyDay = IsLegacyPeriodMarker(options.date)
	local legacyWeek = IsLegacyPeriodMarker(options.dateweek)
	if not (legacyDay or legacyWeek) or record.legacyPeriodBackup then return end
	local backup = {
		date = options.date, dateweek = options.dateweek, weekstart = options.weekstart,
		migratedOn = todayKey, data = {},
	}
	-- Preserve nonzero legacy day/week totals even when the marker does not
	-- match. The archive is never counted in the ledger or lifetime totals.
	for key, category in pairs(record.data) do
		if type(category) == "table" then
			local saved = {}
			for _, mode in ipairs({"Day", "Week"}) do
				if (mode == "Day" and legacyDay or mode == "Week" and legacyWeek) and type(category[mode]) == "table" then
					local income = tonumber(category[mode].In) or 0
					local expense = tonumber(category[mode].Out) or 0
					if income ~= 0 or expense ~= 0 then saved[mode] = {In = income, Out = expense} end
				end
			end
			if next(saved) then backup.data[key] = saved end
		end
	end
	if next(backup.data) then record.legacyPeriodBackup = backup end
end

-- Roll over each character using its own saved period markers, never another character's.
-- The day guard avoids iterating all saved characters on every PLAYER_MONEY event.
function SC.RollPeriods(force, resetSession)
	local now = time()
	local todayKey = date("%Y-%m-%d", now)
	if not force and lastPeriodDay == todayKey then return end
	lastPeriodDay = todayKey
	local month, year = date("%Y-%m", now), date("%Y", now)
	local weekStarts = {}
	for player, record in pairs(Accountant_SaveData) do
		if IsCharacter(record) then
			local options = record.options
			local previousLastSeen = options.lastseen
			if previousLastSeen == nil then previousLastSeen = options.date end
			options.lastseen = NormalizeDate(previousLastSeen) or ""
			-- Keep the original incomplete marker without inventing a date.
			if options.lastseen == "" and IsLegacyPeriodMarker(previousLastSeen) then
				options.legacyLastSeen = options.legacyLastSeen or previousLastSeen
			end
			local weekstart = tonumber(options.weekstart) or 1
			if weekstart < 1 or weekstart > 7 or weekstart % 1 ~= 0 then weekstart = 1 end
			options.weekstart = weekstart
			if not weekStarts[weekstart] then
				local marker, stamp = SC.WeekStart(weekstart, now)
				weekStarts[weekstart] = {marker = marker, stamp = stamp}
			end
			local week = weekStarts[weekstart]
			ArchiveLegacyPeriods(record, todayKey)
			local resetDay = not PeriodMatches(options.date, todayKey, now)
			local resetWeek = not PeriodMatches(options.dateweek, week.marker, week.stamp)
			local resetMonth = options.monthdate ~= month
			local resetYear = options.yeardate ~= year
			for key, category in pairs(SC.data) do
				local saved = record.data[key] or {}
				record.data[key] = saved
				for _, mode in ipairs(SC.log_modes) do
					saved[mode] = saved[mode] or {In = 0, Out = 0}
					saved[mode].In = tonumber(saved[mode].In) or 0
					saved[mode].Out = tonumber(saved[mode].Out) or 0
				end
				if saved.TotalIn ~= nil then saved.Total.In = tonumber(saved.TotalIn) or 0; saved.TotalIn = nil end
				if saved.TotalOut ~= nil then saved.Total.Out = tonumber(saved.TotalOut) or 0; saved.TotalOut = nil end
				if resetSession then saved.Session = {In = 0, Out = 0} end
				if resetDay then saved.Day = {In = 0, Out = 0} end
				if resetWeek then saved.Week = {In = 0, Out = 0} end
				if resetMonth then saved.Month = {In = 0, Out = 0} end
				if resetYear then saved.Year = {In = 0, Out = 0} end
				if player == SC.player then
					for _, mode in ipairs(SC.log_modes) do
						category[mode] = {In = saved[mode].In, Out = saved[mode].Out}
					end
				end
			end
			options.date, options.dateweek, options.monthdate, options.yeardate = todayKey, week.marker, month, year
			options.periodtrackingstart = NormalizeDate(options.periodtrackingstart) or todayKey
		end
	end
end

function SC.WeekStartReset()
	pendingLoot, recentLootMoney = {}, {}
	for _, record in pairs(Accountant_SaveData) do
		if IsCharacter(record) then
			for key in pairs(SC.data) do
				record.data[key].Week = {In = 0, Out = 0}
			end
			record.options.dateweek = SC.WeekStart(record.options.weekstart)
		end
	end
	SC.RollPeriods(true)
	if AccountantFrame:IsVisible() then SC.ShowValues() end
	SC:LDB_Update()
end

function SC.WeeklyReset()
	SC.RollPeriods()
end

-- Keep denomination labels separate from numeric edit-box contents.
function SC.RefreshCacheCurrency()
	local icons = Accountant_SaveData[SC.player].options.coinicons ~= false
	for _, name in ipairs({"Gold", "Silver", "Copper"}) do
		local field = getglobal("AccountantFrameCacheAmount"..name)
		field.Denomination:SetText(icons and ("|TInterface\\MoneyFrame\\UI-"..name.."Icon:12:12|t") or name:sub(1, 1):lower())
	end
end

function SC.CacheFocusNext(field)
	local fields = {AccountantFrameCacheAmountGold, AccountantFrameCacheAmountSilver, AccountantFrameCacheAmountCopper}
	for i, input in ipairs(fields) do
		if field == input then
			local step = IsShiftKeyDown() and -1 or 1
			local nextField = fields[(i - 1 + step) % #fields + 1]
			nextField:SetFocus()
			nextField:HighlightText()
			return
		end
	end
end

function SC.CacheSetCopper(cash)
--
-- Set the cache box values on the frame
--
	local default = "?"
	local total_str, total, gold, silver, copper = SC.NiceCash(cash, false, false)

	if total > 0 then
	else
		-- assume it has not been set or was cleared
		gold = ""
		silver = ""
		copper = ""
	end
	AccountantFrameCacheAmountGold:SetText((gold or default))
	AccountantFrameCacheAmountSilver:SetText((silver or default))
	AccountantFrameCacheAmountCopper:SetText((copper or default))
end

function SC.CacheGetCopper()
--
-- Update the cache box if asked to
--
	local totalCopper = 0;
	local gold = AccountantFrameCacheAmountGold:GetText() --getglobal(moneyFrame:GetName().."Copper"):GetText();
	local silver = AccountantFrameCacheAmountSilver:GetText() --getglobal(moneyFrame:GetName().."Silver"):GetText();
	local copper = AccountantFrameCacheAmountCopper:GetText() --getglobal(moneyFrame:GetName().."Gold"):GetText();

	if ( copper ~= "" ) then
		totalCopper = totalCopper + copper;
	end
	if ( silver ~= "" ) then
		totalCopper = totalCopper + (silver * COPPER_PER_SILVER);
	end
	if ( gold ~= "" ) then
		totalCopper = totalCopper + (gold * COPPER_PER_GOLD);
	end
	return totalCopper;
end

function SC.CacheBoxUpdate()
	--Get the values the user input
	if not IsCharacter(Accountant_SaveData[SC.show_toons]) then return end
	local cache_copper = (SC.CacheGetCopper() or 0)
	Accountant_SaveData[SC.show_toons]["options"].cachebox = cache_copper;
	-- update appropriate values
	SC.ShowValues()

	SC:LDB_Update()
end

function SC.ToonDropDownList()
	SC.Toons = {}
	for player, record in pairs(Accountant_SaveData) do
		if SC.CharacterVisible(player, record, false) then table.insert(SC.Toons, player) end
	end
	table.sort(SC.Toons, CompareCharacters)
end

-- Search filters the menu only; it must never change the selected character,
-- faction/realm scope, or ledger totals until the user chooses a result.
local characterSearch = ""

local function ContainsSearchText(text, term)
	if text:lower():find(term:lower(), 1, true) then return true end
	-- WoW's UTF-8 case-insensitive comparator also handles accented names.
	-- Compare whole characters, rather than slicing through multibyte sequences.
	if not strcmputf8i or not (text:find("[\128-\255]") or term:find("[\128-\255]")) then return false end
	local starts, count = {}, 0
	for index in text:gmatch("()[^\128-\191]") do starts[#starts + 1] = index end
	starts[#starts + 1] = #text + 1
	for _ in term:gmatch("[^\128-\191]") do count = count + 1 end
	for i = 1, #starts - count do
		if strcmputf8i(text:sub(starts[i], starts[i + count] - 1), term) == 0 then return true end
	end
	return false
end

local function MatchesCharacterSearch(player)
	local realm, name = player:match("^([^-]+)%-(.+)$")
	local nameRealm = name and (name.."-"..realm) or player
	-- Require every nonempty word, allowing queries like "alt tarren mill".
	-- Match either name format regardless of the display-format preference.
	for term in characterSearch:gmatch("%S+") do
		if not ContainsSearchText(player, term) and not ContainsSearchText(nameRealm, term) then return false end
	end
	return true
end

local function ClearCharacterSearch()
	-- Change the filter before SetText so its OnTextChanged callback does not
	-- rebuild the menu during a radio response or when the picker is hidden.
	characterSearch = ""
	local search = Accountant_CharSearch
	search:ClearFocus()
	if search:GetText() ~= "" then search:SetText("") end
end

-- Use private, fixed-height rows rather than Blizzard_Menu's shared ScrollBox.
-- Avoid the shared menu path where overlapping rows and secret-value errors were reported.
local PICKER_ROWS, PICKER_ROW_HEIGHT = 12, 20
local PICKER_WIDTH, PICKER_PADDING = 256, 4
local characterPicker

local function RenderCharacterPicker()
	local picker = characterPicker
	if not picker then return end
	local count = #picker.entries
	local visible = math.min(count, PICKER_ROWS)
	local scrollable = count > PICKER_ROWS
	picker:SetSize(PICKER_WIDTH, visible * PICKER_ROW_HEIGHT + 2 * PICKER_PADDING)
	picker.slider:SetShown(scrollable)
	for i, row in ipairs(picker.rows) do
		local entry = picker.entries[picker.offset + i]
		if entry then
			row.entry = entry
			row:SetWidth(PICKER_WIDTH - 2 * PICKER_PADDING - (scrollable and 20 or 0))
			row.label:SetText(entry.text)
			row.marker:SetText(entry.value == SC.show_toons and ">" or "")
			row.label:SetTextColor(entry.value and 1 or 0.6, entry.value and 1 or 0.6, entry.value and 1 or 0.6)
			row:SetEnabled(entry.value ~= nil)
			row:Show()
		else
			row.entry = nil
			row:Hide()
		end
	end
end

function SC.CharDropDown_Close()
	if characterPicker then characterPicker:Hide() end
end

function SC.CharDropDown_OnClick(player)
	-- Close the private popup before changing selection or updating the ledger.
	SC.CharDropDown_Close()
	SC.show_toons = player
	ClearCharacterSearch()
	SC.CharDropDown_Setup()
	SC.OnShow()
end

local function UpdatePickerScroll(picker, offset)
	local maximum = math.max(0, #picker.entries - PICKER_ROWS)
	offset = math.max(0, math.min(maximum, math.floor(offset + 0.5)))
	picker.offset = offset
	if picker.slider:GetValue() ~= offset then picker.slider:SetValue(offset) end
	RenderCharacterPicker()
end

local function PickerMouseWheel(_, delta)
	UpdatePickerScroll(characterPicker, characterPicker.offset - delta * 3)
end

local function CreateCharacterPicker(dropdown)
	local backdrop = {
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 12,
		insets = {left = 2, right = 2, top = 2, bottom = 2},
	}
	dropdown:SetBackdrop(backdrop)
	dropdown:SetBackdropColor(0.04, 0.04, 0.04, 1)
	dropdown:SetBackdropBorderColor(0.55, 0.55, 0.55, 1)
	local picker = CreateFrame("Frame", nil, dropdown, "BackdropTemplate")
	characterPicker = picker
	dropdown.accountantPicker = picker
	picker.entries, picker.rows, picker.offset = {}, {}, 0
	picker:SetPoint("TOPLEFT", dropdown, "BOTTOMLEFT", 0, -2)
	picker:SetFrameStrata("DIALOG")
	picker:SetClampedToScreen(true)
	picker:SetBackdrop(backdrop)
	picker:SetBackdropColor(0.02, 0.02, 0.02, 0.98)
	picker:SetBackdropBorderColor(0.55, 0.55, 0.55, 1)
	picker:EnableMouse(true)
	picker:EnableMouseWheel(true)
	picker:SetScript("OnMouseWheel", PickerMouseWheel)
	picker:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
	picker:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
	picker:SetScript("OnEvent", function(self)
		if not self:IsMouseOver() and not dropdown:IsMouseOver() and not Accountant_CharSearch:IsMouseOver() then
			SC.CharDropDown_Close()
		end
	end)

	local slider = CreateFrame("Slider", nil, picker, "BackdropTemplate")
	picker.slider = slider
	slider:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -5, -7)
	slider:SetPoint("BOTTOMRIGHT", picker, "BOTTOMRIGHT", -5, 7)
	slider:SetWidth(14)
	slider:SetOrientation("VERTICAL")
	slider:EnableMouse(true)
	slider:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
	slider:SetBackdropColor(0.14, 0.14, 0.14, 1)
	slider:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
	slider:GetThumbTexture():SetSize(16, 24)
	slider:SetMinMaxValues(0, 1)
	slider:SetValueStep(1)
	slider:SetObeyStepOnDrag(true)
	slider:SetValue(0)
	slider:EnableMouseWheel(true)
	slider:SetScript("OnMouseWheel", PickerMouseWheel)
	slider:SetScript("OnValueChanged", function(_, value) UpdatePickerScroll(picker, value) end)
	for i = 1, PICKER_ROWS do
		local row = CreateFrame("Button", nil, picker)
		picker.rows[i] = row
		row:SetSize(PICKER_WIDTH - 2 * PICKER_PADDING, PICKER_ROW_HEIGHT)
		row:SetPoint("TOPLEFT", picker, "TOPLEFT", PICKER_PADDING, -PICKER_PADDING - (i - 1) * PICKER_ROW_HEIGHT)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		row.marker = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		row.marker:SetPoint("LEFT", row, "LEFT", 3, 0)
		row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.label:SetPoint("LEFT", row, "LEFT", 16, 0)
		row.label:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		row.label:SetJustifyH("LEFT")
		row.label:SetWordWrap(false)
		row:EnableMouseWheel(true)
		row:SetScript("OnMouseWheel", PickerMouseWheel)
		row:SetScript("OnClick", function(self)
			if self.entry and self.entry.value then SC.CharDropDown_OnClick(self.entry.value) end
		end)
	end
	picker:Hide()
	return picker
end

function SC.CharDropDown_Setup()
	if not SC.data then return end
	SC.ToonDropDownList()
	if SC.show_toons ~= SC.AllDropdown and not SC.TableContainsValue(SC.Toons, SC.show_toons) then
		SC.show_toons = SC.AllDropdown
	end
	local dropdown = Accountant_CharDropDown
	local picker = characterPicker or CreateCharacterPicker(dropdown)
	dropdown.Label:SetText(SC.show_toons == SC.AllDropdown and L["All Chars"] or SC.CharacterLabel(SC.show_toons))
	local search = Accountant_CharSearch
	if search.Instructions then search.Instructions:SetText(L["Search name or realm"]) end
	local entries = {{text = L["All Chars"], value = SC.AllDropdown}}
	for _, player in ipairs(SC.Toons) do
		if MatchesCharacterSearch(player) then entries[#entries + 1] = {text = SC.CharacterLabel(player), value = player} end
	end
	if characterSearch ~= "" and #entries == 1 then entries[#entries + 1] = {text = L["No matching characters"]} end
	picker.entries = entries
	picker.offset = 0
	picker.slider:SetMinMaxValues(0, math.max(1, #entries - PICKER_ROWS))
	UpdatePickerScroll(picker, 0)
end

function SC.CharDropDown_Open()
	if not SC.data or not Accountant_CharDropDown:IsVisible() then return end
	SC.CharDropDown_Setup()
	characterPicker:Show()
end

function SC.CharDropDown_Toggle()
	if characterPicker and characterPicker:IsShown() then
		SC.CharDropDown_Close()
	else
		SC.CharDropDown_Open()
	end
end

function SC.CharacterSearch_OnTextChanged(search, userInput)
	local query = (search:GetText() or ""):match("^%s*(.-)%s*$")
	if query == characterSearch then return end
	characterSearch = query
	if not SC.data or not characterPicker then return end
	if userInput and search:IsVisible() then
		SC.CharDropDown_Open()
	else
		SC.CharDropDown_Setup()
	end
end

function SC.CharacterSearch_OnEnter(search)
	search:ClearFocus()
	SC.CharDropDown_Open()
end

function SC.CharacterSearch_OnEscape()
	SC.CharDropDown_Close()
	ClearCharacterSearch()
end

function SC.CharacterSearch_OnHide()
	SC.CharDropDown_Close()
	ClearCharacterSearch()
end

function SC.SetRealmFirst(value)
	if type(Accountant_Options) ~= "table" then Accountant_Options = {} end
	Accountant_Options.realmFirst = not not value
	-- Rebuild labels, but leave the character selection, order and page intact.
	if SC.data then
		SC.CharDropDown_Setup()
		if AccountantFrame:IsVisible() then SC.ShowValues() end
	end
end

function SC.SetAllRealms(value)
	Accountant_SaveData[SC.player].options.showallrealms = not not value
	SC.ShowAllRealms = not not value
	SC.characterPage = 1
	SC.CharDropDown_Setup()
	if AccountantFrame:IsVisible() then SC.ShowValues() end
	SC:LDB_Update()
end

function SC.SaveWindowPosition()
	if not SC.data or not Accountant_SaveData[SC.player] then return end
	local point, _, relativePoint, x, y = AccountantFrame:GetPoint()
	if point and relativePoint and x and y then
		Accountant_SaveData[SC.player].options.windowposition = {point = point, relativePoint = relativePoint, x = x, y = y}
	end
end

function SC.StartWindowDrag()
	if SC.data and not Accountant_SaveData[SC.player].options.lockwindow then
		AccountantFrame:StartMoving()
	end
end

function SC.StopWindowDrag()
	AccountantFrame:StopMovingOrSizing()
	SC.SaveWindowPosition()
end

function SC.Button_Alliance_Toggle(self)
--
-- Honor the user's selection to show or hide Alliance characters.
--
	if (self:GetChecked()) then
		Accountant_SaveData[SC.Button_makename()]["options"].showAlliance = true;
	else
		Accountant_SaveData[SC.Button_makename()]["options"].showAlliance = false;
	end
	SC.ShowAlliance = Accountant_SaveData[SC.Button_makename()]["options"].showAlliance
	SC.characterPage = 1
	SC.CharDropDown_Setup()
	SC.ShowValues()
	SC:LDB_Update()
end

function SC.Button_Horde_Toggle(self)
--
-- Honor the user's selection to show or hide Alliance characters.
--
	if (self:GetChecked()) then
		Accountant_SaveData[SC.Button_makename()]["options"].showHorde = true;
	else
		Accountant_SaveData[SC.Button_makename()]["options"].showHorde = false;
	end
	SC.ShowHorde = Accountant_SaveData[SC.Button_makename()]["options"].showHorde
	SC.characterPage = 1
	SC.CharDropDown_Setup()
	SC.ShowValues()
	SC:LDB_Update()
end

function SC.ExportText()
	SC.RollPeriods()
	local lines = {"Character\tCategory\tPeriod\tIncome (copper)\tExpenses (copper)\tPeriod start\tTracked since\tBalance (copper)\tCache (copper)\tLast seen"}
	local players, categories = {}, {}
	for player, record in pairs(Accountant_SaveData) do
		if IsCharacter(record) then table.insert(players, player) end
	end
	for key in pairs(SC.data) do table.insert(categories, key) end
	table.sort(players, CompareCharacters)
	table.sort(categories)
	for _, player in ipairs(players) do
		local record = Accountant_SaveData[player]
		local starts = {Day = record.options.date, Week = record.options.dateweek,
			Month = record.options.monthdate and record.options.monthdate.."-01",
			Year = record.options.yeardate and record.options.yeardate.."-01-01"}
		table.insert(lines, table.concat({SC.CharacterLabel(player), "BALANCE", "Snapshot", "", "", "", "",
			tostring(record.options.totalcash or ""), tostring(record.options.cachebox or 0), record.options.lastseen or ""}, "\t"))
		for _, category in ipairs(categories) do
			for _, mode in ipairs(SC.log_modes) do
				local period = record.data[category][mode]
				table.insert(lines, table.concat({SC.CharacterLabel(player), category, mode, tostring(period.In),
					tostring(period.Out), starts[mode] or "", (mode == "Month" or mode == "Year")
						and record.options.periodtrackingstart or "", "", "", ""}, "\t"))
			end
		end
	end
	return table.concat(lines, "\n")
end

function SC.ShowExport()
	if not SC.data then return end
	if not SC.exportFrame then
		local frame = CreateFrame("Frame", "AccountantExportFrame", UIParent, "BackdropTemplate")
		frame:SetSize(680, 420)
		frame:SetPoint("CENTER")
		frame:SetFrameStrata("DIALOG")
		frame:SetClampedToScreen(true)
		frame:SetBackdrop(BACKDROP_TOAST_12_12)
		frame:EnableMouse(true)
		tinsert(UISpecialFrames, "AccountantExportFrame")
		local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		title:SetPoint("TOPLEFT", 20, -15)
		title:SetText(L["Export saved totals"])
		local help = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		help:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
		help:SetText(L["Copy the tab-separated totals (Ctrl+A, Ctrl+C). Individual transactions are not stored."])
		local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -5, -5)
		close:SetScript("OnClick", function() frame:Hide() end)
		local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 20, -58)
		scroll:SetPoint("BOTTOMRIGHT", -35, 20)
		local edit = CreateFrame("EditBox", nil, scroll)
		edit:SetMultiLine(true)
		edit:SetFontObject(ChatFontNormal)
		edit:SetWidth(610)
		edit:SetAutoFocus(false)
		scroll:SetScrollChild(edit)
		edit:SetScript("OnEscapePressed", function() frame:Hide() end)
		frame:Hide()
		SC.exportFrame, SC.exportEdit = frame, edit
	end
	SC.exportFrame:Show()
	SC.exportEdit:SetText(SC.ExportText())
	SC.exportEdit:HighlightText()
	SC.exportEdit:SetFocus()
end

function SC.ShowUsage()
	SC.Print("/accountant log | verbose | week\n");
end

function SC.Slash(msg)
--
-- Consume and act on the Accountant slash commands
--
	if msg == nil or msg == "" then
		msg = "log";
	end
	local args = {n=0}
	local function helper(word) table.insert(args, word) end
	string.gsub(msg, "[_%w]+", helper);
	if args[1] == 'log'  then
		AccountantFrame:Show();
	elseif args[1] == 'verbose' then
		if SC.verbose == nil then
			SC.verbose = 1;
			SC.Print("Verbose Mode On");
		else
			SC.verbose = nil;
			SC.Print("Verbose Mode Off");
		end
	elseif args[1] == 'show_events' then
		if SC.show_events == nil then
			SC.show_events = 1;
			SC.Print("show_events Mode On");
		else
			SC.show_events = nil;
			SC.Print("show_events Mode Off");
		end
	elseif args[1] == 'show_setup' then
		if SC.show_setup == nil then
			SC.show_setup = 1;
			SC.Print("show_setup Mode On");
		else
			SC.show_setup = nil;
			SC.Print("show_setup Mode Off");
		end
	elseif args[1] == 'week' then
		SC.Print(SC.FormatDate(SC.WeekStart()));
	elseif args[1] == 'toons' then
		SC.ToonShow()
	else
		SC.ShowUsage();
	end
end

function SC.OnEvent(event, arg1, arg2)
--
-- Handle the events Accountant registered for
--
	local oldmode = SC.mode;
--[
	if SC.show_events then
		SC.Print(
         "show_events "
			..GREEN_FONT_COLOR_CODE.."ev: "
			..event
			.." arg: "
         ..(arg1 or "nyl")
			);
	end
	--]]
	if event == "PLAYER_ENTERING_WORLD" then worldActive = true end
	if ( event == "UNIT_NAME_UPDATE" and arg1 == "player" )
		or (event=="PLAYER_ENTERING_WORLD") then
		if not worldActive then return end
		if (SC.got_name) then
			if event == "PLAYER_ENTERING_WORLD" then
				SC.RefreshConnectedRealms()
				if not SC.CharacterVisible(SC.show_toons, Accountant_SaveData[SC.show_toons], false)
					and SC.show_toons ~= SC.AllDropdown then SC.show_toons = SC.AllDropdown end
				SC.CharDropDown_Setup()
				SC.RollPeriods()
				-- Reconcile only now, when GetMoney again reports the live balance.
				SC.UpdateLog()
				SC.ScheduleRefresh()
			end
			return
		end
		local playerName = UnitName("player");
		if ( playerName ~= UNKNOWNBEING
			and playerName ~= UNKNOWNOBJECT
			and playerName ~= nil ) then
			if SC.show_start then
				SC.Print("setup: init start");
			end
			SC.got_name = true;
			SC.OnLoad();
			-- Create the options structures
			SC.InitOptions()
			if SC.show_start then
				SC.Print("setup: init end");
			end
		end
		return;
	end
	if event == "PLAYER_LEAVING_WORLD" then
		worldActive = false
		if not SC.got_name or not SC.data then return end
		-- Only a bank observation captured while the player was still live is
		-- safe to settle. Never read GetMoney or the bank during world teardown.
		if (SC.bankopened or bankClosing) and pendingBankCash ~= nil and pendingBankBalance ~= nil then
			SC.FlushBankMoney(pendingBankCash, pendingBankBalance)
		end
		pendingBankCash, pendingBankBalance = nil, nil
		bankRefreshGeneration = bankRefreshGeneration + 1
		bankRefreshPending, bankClosing = false, false
		SC.bankopened, SC.could_repair = false, false
		SC.mode = ""
		mailOpen, pendingMail = false, {}
		lootOpen, lootSawCoins, lootReceived, lootGraceUntil = false, false, false, nil
		pendingLoot, recentLootMoney = {}, {}
		tradeExpected, tradeExpires = nil, nil
		ClearRepairTracking()
		repairPurchaseUntil, repairClosedAt, repairOpenedAt = nil, nil, nil
		vendorBurst = nil
		-- Retain the last reliable balance, not a transient zero on logout.
		-- save the current tab for next login
		Accountant_SaveData[Accountant.player]["options"]["current_tab"] =
			SC.current_tab
		Accountant_SaveData[Accountant.player]["options"]["show_toons"] =
			SC.show_toons
		return;
	end
	if not worldActive or not SC.got_name or not SC.data then return end
	if event == "MERCHANT_SHOW" then
		SC.mode = "MERCH"
		SC.could_repair = CanMerchantRepair()
		local now = GetTime()
		PruneRepairTracking(now)
		-- An auto-repair hook can run before our MERCHANT_SHOW handler.
		if not (repairAttempt and repairAttempt.early) then
			ClearRepairTracking()
		else
			repairAttempt.early = nil
		end
		repairPurchaseUntil, repairClosedAt, repairOpenedAt = nil, nil, now
		if vendorBurst and (vendorBurst.closed or now > vendorBurst.expires) then vendorBurst = nil end
		if SC.could_repair then GetVendorBurst() end
		SC.repair_cost = SC.could_repair and (tonumber((GetRepairAllCost())) or 0) or 0
	elseif event == "MERCHANT_CLOSED" then
		-- GetRepairAllCost is not reliable once the vendor is closed.
		SC.could_repair = false
		repairClosedAt = GetTime()
		if vendorBurst then vendorBurst.closed = true; ScheduleVendorBurst(vendorBurst) end
		repairPurchaseUntil = nil
		if SC.mode == "MERCH" then SC.mode = "" end
	elseif event == "MERCHANT_UPDATE" or event == "UPDATE_INVENTORY_DURABILITY" then
		ObserveRepairQuote()
		if event == "MERCHANT_UPDATE" then ObserveVendorSales() end
	elseif event == "TAXIMAP_OPENED" then
		SC.mode = "TAXI";
	elseif event == "TAXIMAP_CLOSED" then
		-- Commented out due to taximap closing before money transaction
		-- SC.mode = "";
	elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
		if not lootOpen then lootSawCoins, lootReceived = false, false end
		lootOpen, lootGraceUntil = true, nil
		ObserveLootSlots()
		SC.mode = "LOOT"
	elseif event == "LOOT_CLOSED" then
		-- Auto-loot may close before PLAYER_MONEY. Retain a brief fallback
		-- only if the open loot contained actual coins not yet observed.
		if lootOpen and lootSawCoins and not lootReceived then lootGraceUntil = GetTime() + 0.5 end
		lootOpen = false
		if SC.mode == "LOOT" then SC.mode = "" end
	elseif event == "CHAT_MSG_MONEY" then
		SC.ObserveLootReceipt(arg1)
	elseif event == "TRADE_SHOW" then
		SC.mode = "TRADE"
		tradeExpected, tradeExpires = nil, nil
	elseif event == "TRADE_ACCEPT_UPDATE" then
		-- Some clients never report both flags together when the player accepts first.
		-- Cancellation clears this short-lived expectation, which must match the debit/credit exactly.
		if arg1 == 1 or arg1 == true or arg2 == 1 or arg2 == true then
			tradeExpected = (GetTargetTradeMoney() or 0) - (GetPlayerTradeMoney() or 0)
			tradeExpires = GetTime() + 2
		else
			tradeExpected, tradeExpires = nil, nil
		end
	elseif event == "TRADE_REQUEST_CANCEL" then
		tradeExpected, tradeExpires = nil, nil
		if SC.mode == "TRADE" then SC.mode = "" end
	elseif event == "TRADE_CLOSED" then
		if SC.mode == "TRADE" then SC.mode = "" end
		-- A successful trade can close before PLAYER_MONEY; retain only its exact accepted amount.
		if tradeExpected then tradeExpires = GetTime() + 2 end
	elseif event == "QUEST_COMPLETE" then
		SC.mode = "QUEST";
	elseif event == "QUEST_FINISHED" then
		-- Commented out due to quest window closing before money transaction
		-- SC.mode = "";
	elseif event == "MAIL_SHOW" then
		mailOpen, pendingMail = true, {}
		SC.mode = "MAIL"
	elseif event == "MAIL_FAILED" then
		-- The event does not identify a gold amount reliably; fall back to
		-- ordinary context instead of matching a failed request later.
		pendingMail = {}
	elseif event == "MAIL_CLOSED" then
		mailOpen = false
		-- Collection can finish after the mailbox closes. Keep only a short
		-- grace period for already-observed requests.
		local expires = GetTime() + 2
		for _, entry in ipairs(pendingMail) do entry.expires = math.min(entry.expires, expires) end
		if SC.mode == "MAIL" then SC.mode = "" end
	elseif event == "TRAINER_SHOW" then
		SC.mode = "TRAIN";
	elseif event == "TRAINER_CLOSED" then
		SC.mode = "";
	elseif event == "AUCTION_HOUSE_SHOW" then
		SC.mode = "AH";
	elseif event == "AUCTION_HOUSE_CLOSED" then
		SC.mode = "";
	--elseif event == "RESPEC_AZERITE_EMPOWERED_ITEM_OPENED" then
	--	SC.mode = "RFRG";
	--elseif event == "AZERITE_EMPOWERED_ITEM_SELECTION_UPDATED" then
	--	SC.mode = "";
	elseif event == "GARRISON_ARCHITECT_OPENED" then
		SC.mode = "GARR";
		--DEFAULT_CHAT_FRAME:AddMessage("Ding, something works!");
	elseif event == "GARRISON_ARCHITECT_CLOSED" then
		SC.mode = "";
		--DEFAULT_CHAT_FRAME:AddMessage("Ding, something works!");
	elseif event == "GARRISON_MISSION_NPC_OPENED" then
		SC.mode = "GARR";
		--DEFAULT_CHAT_FRAME:AddMessage("Ding, something works!");
	elseif event == "GARRISON_MISSION_NPC_CLOSED" then
		SC.mode = "";
		--DEFAULT_CHAT_FRAME:AddMessage("Ding, something works!");
	elseif event == "GARRISON_SHIPYARD_NPC_OPENED" then
		SC.mode = "GARR";
	elseif event == "GARRISON_SHIPYARD_NPC_CLOSED" then
		SC.mode = "";
	elseif event == "TRANSMOGRIFY_OPEN" then
		SC.mode = "TMG";
	elseif event == "TRANSMOGRIFY_CLOSE" then
		SC.mode = "";
	elseif event == "BLACK_MARKET_OPEN" then
		SC.mode = "BMAH";
		--debug
		--DEFAULT_CHAT_FRAME:AddMessage("Ding, something works!");
	elseif event == "BLACK_MARKET_CLOSE" then
		SC.mode = "";
		--debug
		--DEFAULT_CHAT_FRAME:AddMessage("Ding, something works again.!");
	elseif event == "CRAFTINGORDERS_SHOW_CUSTOMER" then
		SC.mode = "CO";
	elseif event == "CRAFTINGORDERS_FULFILL_ORDER_RESPONSE" then
		SC.mode = "CO";
	elseif event == "CRAFTINGORDERS_HIDE_CUSTOMER" then
		SC.mode = "";
	elseif event == "BANKFRAME_OPENED" then
		if bankClosing then SC.FlushBankMoney(pendingBankCash, pendingBankBalance) end
		SC.UpdateLog()
		SC.bankcash = SC.last_money
		SC.bankwarbandcash = C_Bank.FetchDepositedMoney(2) or 0
		pendingBankCash, pendingBankBalance = nil, nil
		SC.bankopened = true
		SC.mode = "BANK"
	elseif event == "BANKFRAME_CLOSED" then
		if SC.bankopened then
			-- A transfer can complete after the bank is closed. Retain only
			-- the observations from this interaction for a short grace period.
			SC.ScheduleBankMoney()
			SC.bankopened, bankClosing = false, true
			if SC.BankMoneyMatched() then SC.FlushBankMoney(pendingBankCash, pendingBankBalance) end
		end
		if SC.mode == "BANK" then SC.mode = "" end
	elseif event == "PLAYERBANKSLOTS_CHANGED" or event == "ACCOUNT_MONEY" then
		if SC.bankopened then
			SC.ScheduleBankMoney()
		elseif bankClosing and event == "ACCOUNT_MONEY" then
			local bank = C_Bank.FetchDepositedMoney(2)
			if bank ~= nil then pendingBankBalance = bank end
			if SC.BankMoneyMatched() then SC.FlushBankMoney(pendingBankCash, pendingBankBalance) end
		else
			SC.ScheduleRefresh()
		end
	elseif event == "PLAYER_MONEY" then
		if SC.bankopened then
			SC.ScheduleBankMoney()
		elseif bankClosing then
			local cash = GetMoney()
			local bankDelta = pendingBankBalance - SC.bankwarbandcash
			local cashDelta = cash - SC.bankcash
			-- Outside the bank, only a wallet event that exactly completes an
			-- already-observed transfer is allowed to join the closed session.
			if SC.mode == "" and bankDelta ~= 0 and cashDelta == -bankDelta then
				SC.FlushBankMoney(cash, pendingBankBalance)
			else
				SC.FlushBankMoney(pendingBankCash, pendingBankBalance)
				SC.UpdateLog(nil, nil, nil, true)
			end
		else
			SC.UpdateLog(nil, nil, nil, true)
		end
	end
	if SC.verbose and SC.mode ~= oldmode then
        SC.Print("Accountant mode changed to '"..SC.mode.."'");
    end
end

-- ACCOUNT_MONEY and PLAYER_MONEY can arrive in either order, including
-- across separate frames. Do not classify an unmatched leg as a bank fee
-- until it has had a bounded opportunity to reconcile with the other leg.
function SC.BankMoneyMatched()
	return pendingBankCash ~= nil and pendingBankBalance ~= nil
		and pendingBankCash - SC.bankcash == SC.bankwarbandcash - pendingBankBalance
end

function SC.FlushBankMoney(cash, bank)
	if not SC.bankopened and not bankClosing then return end
	if not worldActive and (cash == nil or bank == nil) then return end
	cash = cash or GetMoney()
	bank = bank or C_Bank.FetchDepositedMoney(2) or SC.bankwarbandcash
	pendingBankCash, pendingBankBalance = nil, nil
	bankRefreshGeneration = bankRefreshGeneration + 1
	bankRefreshPending, bankClosing = false, false
	local cashDelta = cash - SC.bankcash
	local bankDelta = bank - SC.bankwarbandcash
	local recorded = cashDelta
	if cashDelta < 0 and bankDelta > 0 then
		recorded = cashDelta + math.min(-cashDelta, bankDelta)
	elseif cashDelta > 0 and bankDelta < 0 then
		recorded = cashDelta - math.min(cashDelta, -bankDelta)
	end
	SC.bankcash, SC.bankwarbandcash = cash, bank
	SC.UpdateLog("BANK", recorded, cash)
	SC.ScheduleRefresh()
end

function SC.ScheduleBankMoney()
	if not worldActive or not SC.bankopened then return end
	-- Keep the most recent live observation for a logout before settlement.
	pendingBankCash = GetMoney()
	pendingBankBalance = C_Bank.FetchDepositedMoney(2) or pendingBankBalance or SC.bankwarbandcash
	if bankRefreshPending then return end
	bankRefreshPending = true
	local generation = bankRefreshGeneration
	local function refreshObservation()
		if SC.bankopened then
			pendingBankCash = GetMoney()
			pendingBankBalance = C_Bank.FetchDepositedMoney(2) or pendingBankBalance or SC.bankwarbandcash
		end
	end
	local function settle()
		if generation ~= bankRefreshGeneration or not worldActive or not (SC.bankopened or bankClosing) then return end
		refreshObservation()
		SC.FlushBankMoney(pendingBankCash, pendingBankBalance)
	end
	C_Timer.After(0.1, function()
		if generation ~= bankRefreshGeneration or not worldActive or not (SC.bankopened or bankClosing) then return end
		refreshObservation()
		if SC.BankMoneyMatched() then
			SC.FlushBankMoney(pendingBankCash, pendingBankBalance)
		else
			C_Timer.After(BANK_SETTLE_TIMEOUT, settle)
		end
	end)
end

function SC.NiceCash(value, show_zero, show_neg, broker)
--
-- Take the 'amount' of gold and make it into a nice, colorful string
-- of g s c (gold silver copper)
--
	local neg1 = ""
	local agold = 10000;
	local asilver = 100;
	local outstr = "";
	local gold = 0;
	local gold_str = ""
	local gc = "|cFFFFFF00"
	local silver = 0;
	local silver_str = ""
	local sc = "|cFFCCCCCC"
	local copper = 0;
	local copper_str = ""
	local cc = "|cFFFF6600"
	local amount = (value or 0)
	local cash = (amount or 0)
	local k
	local goldcom = gold

	if show_neg then
		if amount < 0 then
			neg1 = "|cffFF0000" .." - "..FONT_COLOR_CODE_CLOSE
		elseif amount > 0 then
			neg1 = "|cff00FF00" .." + "..FONT_COLOR_CODE_CLOSE
		end
	end
	if amount < 0 then
		amount = amount * -1
	end

	if amount == 0 then
		if show_zero then
			copper_str = cc..(amount or "?").."c"..FONT_COLOR_CODE_CLOSE
		end
	elseif amount > 0 then
		-- figure out the gold - silver - copper components
		gold = (math.floor(amount / agold) or 0)
		amount = amount - (gold * agold);
		silver = (math.floor(amount / asilver) or 0)
		copper = amount - (silver * asilver)
		-- now make them line up in a column
		if gold > 0 then
			 goldcom = gold
			     while true do
				     goldcom, k = string.gsub(goldcom, "^(-?%d+)(%d%d%d)", '%1,%2')
				   if (k==0) then
				      break
				   end
			   end
			gold_str = gc..(goldcom or "?").."g "..FONT_COLOR_CODE_CLOSE
			silver_str = sc..(string.format("%02d", silver) or "?").."s "..FONT_COLOR_CODE_CLOSE
			copper_str = cc..(string.format("%02d", copper) or "?").."c"..FONT_COLOR_CODE_CLOSE
		elseif (silver > 0) then
			silver_str = sc..(silver or "?").."s "..FONT_COLOR_CODE_CLOSE
			copper_str = cc..(string.format("%02d", copper) or "?").."c"..FONT_COLOR_CODE_CLOSE
		elseif (copper > 0) then
			copper_str = cc..(copper or "?").."c"..FONT_COLOR_CODE_CLOSE
		end
	end

	local options = Accountant_SaveData and Accountant_SaveData[SC.player] and Accountant_SaveData[SC.player].options
	if broker and options and options.brokergoldonly then
		gold_str = gc..tostring(goldcom).."g"..FONT_COLOR_CODE_CLOSE
		silver_str, copper_str = "", ""
	end
	if options and options.coinicons ~= false then
		gold_str = gold_str:gsub("g", "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t")
		silver_str = silver_str:gsub("s", "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12|t")
		copper_str = copper_str:gsub("c(%s*|r)", "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12|t%1")
	end

	-- build the return string
	outstr = outstr
		..neg1
		..gold_str
		..silver_str
		..copper_str
--[[
SC.Print("Acc cash:"
..(gold or "?").."g "
..(silver or "?").."s "
..(copper or "?").."c "
..(outstr or "?")
);
--]]
	return outstr, cash, gold, silver, copper
end

-- The summary value anchors are each 180 UI units wide. Give every
-- denomination separate number and suffix regions so proportional glyphs,
-- texture widths and signs cannot shift the neighboring denominations.
local cashRows = {}
local summaryDenominations = {
	{letter="g", icon="Gold", color="|cFFFFFF00", suffixX=-78, numberX=-91, numberWidth=89},
	{letter="s", icon="Silver", color="|cFFCCCCCC", suffixX=-39, numberX=-52, numberWidth=24},
	{letter="c", icon="Copper", color="|cFFFF6600", suffixX=0, numberX=-13, numberWidth=24},
}

-- Table cells are narrower than the summary. Use a compact 155-unit
-- denomination layout with a five-unit right inset, including All Chars.
local tableDenominations = {
	{letter="g", icon="Gold", color="|cFFFFFF00", suffixX=-68, numberX=-81, numberWidth=74},
	{letter="s", icon="Silver", color="|cFFCCCCCC", suffixX=-34, numberX=-47, numberWidth=19},
	{letter="c", icon="Copper", color="|cFFFF6600", suffixX=0, numberX=-13, numberWidth=19},
}

local function CashRegion(anchor, x, width)
	local region = AccountantFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	region:SetSize(width, 12)
	region:SetJustifyH("RIGHT")
	region:SetJustifyV("MIDDLE")
	region:SetWordWrap(false)
	region:SetPoint("RIGHT", anchor, "RIGHT", x, 0)
	return region
end

local function SetCashRegions(anchor, value, showSign, denominations, inset)
	-- Keep the original fixed-size FontString as the alignment anchor.
	anchor:SetText("")
	local row = cashRows[anchor]
	if not row then
		if value == nil then return end
		row = {}
		for i, denomination in ipairs(denominations) do
			row[i] = {
				number = CashRegion(anchor, denomination.numberX - inset, denomination.numberWidth),
				suffix = CashRegion(anchor, denomination.suffixX - inset, 12),
			}
		end
		cashRows[anchor] = row
	end

	local texts = {}
	local first
	if value ~= nil then
		local _, _, gold, silver, copper = SC.NiceCash(value, true, false)
		if gold > 0 then
			texts[1] = (string.format("%.0f", gold):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
		end
		if gold > 0 or silver > 0 then
			texts[2] = gold > 0 and string.format("%02d", silver) or tostring(silver)
		end
		texts[3] = (gold > 0 or silver > 0) and string.format("%02d", copper) or tostring(copper)
		first = texts[1] and 1 or (texts[2] and 2 or 3)
	end

	local options = Accountant_SaveData and Accountant_SaveData[SC.player] and Accountant_SaveData[SC.player].options
	local icons = options and options.coinicons ~= false
	for i, denomination in ipairs(denominations) do
		local number, suffix = "", ""
		if texts[i] then
			number = denomination.color..texts[i]..FONT_COLOR_CODE_CLOSE
			if i == first and showSign and value ~= 0 then
				number = (value > 0 and "|cff00FF00+ " or "|cffFF0000- ")..FONT_COLOR_CODE_CLOSE..number
			end
			if icons then
				suffix = "|TInterface\\MoneyFrame\\UI-"..denomination.icon.."Icon:12:12|t"
			else
				suffix = denomination.color..denomination.letter..FONT_COLOR_CODE_CLOSE
			end
		end
		row[i].number:SetText(number)
		row[i].suffix:SetText(suffix)
	end
end

function SC.SetSummaryCash(anchor, value, showSign)
	SetCashRegions(anchor, value, showSign, summaryDenominations, 0)
end

function SC.SetTableCash(anchor, value, showZero)
	if value == 0 and not showZero then value = nil end
	SetCashRegions(anchor, value, false, tableDenominations, 5)
end

function SC.WeekStart(weekstart, stamp)
	weekstart = weekstart or Accountant_SaveData[SC.player].options.weekstart
	local today = date("*t", stamp or time())
	today.day = today.day - ((today.wday - weekstart) % 7)
	today.hour, today.min, today.sec, today.isdst = 12, 0, 0, nil
	local weekStamp = time(today)
	return date("%Y-%m-%d", weekStamp), weekStamp
end

function SC.GetDetailForToons(mode, for_display, allCharacters)
	local totalIn, totalOut = 0, 0
	local rows = {}
	for key in pairs(SC.data) do rows[key] = {In = 0, Out = 0} end
	for player, record in pairs(Accountant_SaveData) do
		if SC.CharacterVisible(player, record, not allCharacters) then
			for key, row in pairs(rows) do
				local period = record.data[key] and record.data[key][mode]
				if period then
					row.In = row.In + (tonumber(period.In) or 0)
					row.Out = row.Out + (tonumber(period.Out) or 0)
				end
			end
		end
	end
	for key, row in pairs(rows) do
		totalIn = totalIn + row.In
		totalOut = totalOut + row.Out
		if for_display then
			SC.SetTableCash(getglobal("AccountantFrameRow"..SC.data[key].InPos.."In"), row.In)
			SC.SetTableCash(getglobal("AccountantFrameRow"..SC.data[key].InPos.."Out"), row.Out)
		end
	end
	return totalIn, totalOut, rows
end

local function CharacterCash(record)
	local cash = tonumber(record.options.totalcash)
	return cash and cash - (tonumber(record.options.cachebox) or 0)
end

function SC.GetCashForToons()
	local total = 0
	for player, record in pairs(Accountant_SaveData) do
		if SC.CharacterVisible(player, record, true) then total = total + (CharacterCash(record) or 0) end
	end
	return total
end

function SC.GetCashForAllToons(for_display)
	local alltotal, characters = 0, {}
	for player, record in pairs(Accountant_SaveData) do
		if SC.CharacterVisible(player, record, false) then
			alltotal = alltotal + (CharacterCash(record) or 0)
			if for_display then table.insert(characters, player) end
		end
	end
	if for_display then
		table.sort(characters, CompareCharacters)
		local pages = math.max(1, math.ceil(#characters / SC.MaxRows))
		SC.characterPage = math.max(1, math.min(SC.characterPage, pages))
		for row = 1, SC.MaxRows do
			local player = characters[(SC.characterPage - 1) * SC.MaxRows + row]
			local record = player and Accountant_SaveData[player]
			local rowFrame = getglobal("AccountantFrameRow"..row)
			rowFrame.characterKey = player
			rowFrame:EnableMouse(player ~= nil)
			getglobal("AccountantFrameRow"..row.."Title"):SetText(player and SC.CharacterLabel(player) or "")
			local balance = record and CharacterCash(record)
			local moneyCell = getglobal("AccountantFrameRow"..row.."In")
			SC.SetTableCash(moneyCell, balance, true)
			if record and balance == nil then moneyCell:SetText(L["Unknown"]) end
			local dateCell = getglobal("AccountantFrameRow"..row.."Out")
			SC.SetTableCash(dateCell, nil)
			local lastSeen = record and SC.FormatDate(record.options.lastseen) or ""
			if record and lastSeen == "" then lastSeen = record.options.legacyLastSeen or "" end
			dateCell:SetText(lastSeen)
		end
		AccountantFrameCharacterPrevious:SetEnabled(SC.characterPage > 1)
		AccountantFrameCharacterNext:SetEnabled(SC.characterPage < pages)
		AccountantFrameCharacterPage:SetText(SC.characterPage.." / "..pages)
	end
	return alltotal
end

function SC.SelectCharacterRow(row)
	if SC.current_tab ~= 5 or not row.characterKey then return end
	SC.show_toons = row.characterKey
	SC.current_tab = 1
	SC.CharDropDown_Setup()
	SC.OnShow()
end

function SC.ChangeCharacterPage(delta)
	SC.characterPage = SC.characterPage + delta
	SC.ShowValues()
end

function SC.ShowValues(preserveCacheInput) -- Set the Accountant values based on the user selection
	SC.RollPeriods()

	local str_pos
	local strtmp = "<nyl>"
	local tmpstr1 = "<nyl>"
	local tmpstr2 = "<nyl>"
	local tmpstr3 = "<nyl>"
	local diff = 0

	-- charachter totals
	local alltotal;

	-- Make sure we start fresh
	alltotal = 0;

	local TotalWarband = C_Bank.FetchDepositedMoney(2) or 0;

	SC.SetLabels();
	if SC.current_tab ~= 5 then
		local TotalIn, TotalOut = SC.GetDetailForToons(SC.TabMode(), true)
		diff = (TotalOut-TotalIn or 0);

		SC.SetSummaryCash(AccountantFrameTotalInValue, TotalIn)
		SC.SetSummaryCash(AccountantFrameTotalOutValue, TotalOut)
		SC.SetSummaryCash(AccountantFrameTotalFlowValue, diff)

		if diff > 0 then
			AccountantFrameTotalFlow:SetText("|cFFFF3333"..L["Net Loss"]..":");
		elseif diff < 0 then
			AccountantFrameTotalFlow:SetText("|cFF00FF00"..L["Net Profit"]..":");
		else
			AccountantFrameTotalFlow:SetText(L["Net Profit / Loss"]..":");
		end

		alltotal = SC.GetCashForToons()
	else
		alltotal = SC.GetCashForAllToons(true)
	end

--	SetPortraitTexture(AccountantFramePortrait, "player");

	if (SC.show_toons == SC.AllDropdown) or (SC.current_tab == 5) then
		SC.CacheSetCopper(0)
		AccountantFrameCacheBox:Hide()
		AccountantFrameCacheAmount:Hide()
		AccountantFrameCacheUpdate:Hide()
	else
		AccountantFrameCacheBox:Show()
		if not preserveCacheInput then
			SC.CacheSetCopper((Accountant_SaveData[SC.show_toons]["options"].cachebox or 0))
		end
		AccountantFrameCacheAmount:Show()
		AccountantFrameCacheUpdate:Show()
	end

	if SC.current_tab == 3 then
		AccountantFrameExtra:SetText(L["Week Start"]..":");
		AccountantFrameExtraValue:SetText(SC.FormatDate(Accountant_SaveData[SC.player].options.dateweek));
	elseif SC.TabMode() == "Month" or SC.TabMode() == "Year" then
		local start = Accountant_SaveData[SC.player].options.periodtrackingstart
		local periodStart = SC.TabMode() == "Month" and date("%Y-%m-01") or date("%Y-01-01")
		AccountantFrameExtra:SetText((start > periodStart and L["Tracking since"] or L["Period start"])..":")
		AccountantFrameExtraValue:SetText(SC.FormatDate(start > periodStart and start or periodStart))
	else
		AccountantFrameExtra:SetText("");
		AccountantFrameExtraValue:SetText("");
	end

	SC.SetSummaryCash(AccountantFrameTotalWarbandValue, TotalWarband)
	SC.SetSummaryCash(AccountantFrameMoneyTotalValue, alltotal + TotalWarband, true)

	SC.RefreshTabSelection();
end

function SC.OnShow()
--
-- Show the Accountant window on request
--
	if not SC.got_name or not SC.data then return end
	SC.RollPeriods()
	SC.ShowValues()
	SC:LDB_Update()
end

function SC.OnHide()
	SC.CharDropDown_Close()
	-- This is an independent addon window, not a Blizzard managed panel.
end

function SC.Print(msg)
--
-- Accountant print - debug or user requested info
--
--	DEFAULT_CHAT_FRAME:AddMessage(format("Accountant: "..msg));
	DEFAULT_CHAT_FRAME:AddMessage("|cFFFFFF00".."Acc: "..FONT_COLOR_CODE_CLOSE..msg);
end

function SC.Print2(msg)
--
-- Accountant print used mainly for debug
--
	ChatFrame4:AddMessage(format("Accountant: "..msg));
end

local function RecordMoneyChange(record, mode, diff)
	if not SC.data[mode] then mode = "OTHER" end
	local direction = diff > 0 and "In" or "Out"
	for _, logmode in ipairs(SC.log_modes) do
		local period = SC.data[mode][logmode]
		period[direction] = period[direction] + math.abs(diff)
		record.data[mode][logmode][direction] = period[direction]
	end
	if SC.verbose then SC.Print("Money change "..SC.NiceCash(diff, true, true).." ("..mode..")") end
end

-- Move only a recent, exact wallet increase, never add chat money to the
-- wallet independently. This handles chat arriving after PLAYER_MONEY.
function SC.ObserveLootReceipt(message)
	local amount = LootReceiptAmount(message)
	if not amount or SC.bankopened or bankClosing then return end
	local now = GetTime()
	PruneLootMoney(now)
	pendingLoot[#pendingLoot + 1] = {amount = amount, expires = now + LOOT_CONFIRM_TIMEOUT}
	for i, entry in ipairs(recentLootMoney) do
		if entry.day == date("%Y-%m-%d") and entry.data == SC.data then
			if MatchLootReceipts(entry.amount) then
				table.remove(recentLootMoney, i)
				if entry.mode == "OTHER" then
					local record = Accountant_SaveData[SC.player]
					for _, period in ipairs(SC.log_modes) do
						if SC.data.OTHER[period].In < entry.amount then return end
					end
					for _, period in ipairs(SC.log_modes) do
						local other = SC.data.OTHER[period]
						other.In = other.In - entry.amount
						record.data.OTHER[period].In = other.In
					end
					RecordMoneyChange(record, "LOOT", entry.amount)
					vendorBurst = nil -- an unrelated loot gain invalidates a mixed vendor journal
					SC.ScheduleRefresh()
				end
				return
			end
		end
	end
end

-- If a wallet event nets several merchant sales against a repair, recover
-- the gross amounts only when actual buyback receipts independently confirm
-- sale proceeds and the repair evidence supports the remaining debit.
function SC.ReconcileVendorBurst(burst)
	if not worldActive or not SC.data or burst.day ~= date("%Y-%m-%d") or GetTime() > burst.expires then return end
	if not burst.repair or burst.sales <= 0 or not burst.observedMoney then return end
	local sales = burst.sales
	local repair = sales - burst.net
	if repair <= 0 then return end
	local expected = burst.repair
	local limit = expected.confirmed or expected.quote
	local complete = burst.requestsKnown and burst.requested > 0 and burst.requested == sales
	local known = (expected.quote > 0 and repair == expected.quote) or
		(expected.confirmed and repair == expected.confirmed) or
		(expected.guild and complete and limit and limit > 0 and repair <= limit)
	-- If the opening quote already vanished or guild funds covered part of
	-- the bill, don't infer a repair from a partially observed buyback list.
	-- A quote-less opening repair can be split if every requested sale
	-- price is independently confirmed by the buyback changes.
	if not known and not (expected.opening and expected.quote == 0 and complete) then return end
	local alreadyIn, alreadyRepair = 0, 0
	for mode, totals in pairs(burst.raw) do
		alreadyIn = alreadyIn + totals.In
		if mode == "REPAIRS" then alreadyRepair = alreadyRepair + totals.Out end
	end
	if alreadyIn > sales or alreadyRepair > repair then return end
	if alreadyIn == sales and alreadyRepair == repair then return end
	local record = Accountant_SaveData[SC.player]
	-- Validate all periods before moving any totals (e.g. data cleared).
	for mode, totals in pairs(burst.raw) do
		for _, period in ipairs(SC.log_modes) do
			local value = SC.data[mode][period]
			if value.In < totals.In or value.Out < totals.Out then return end
		end
	end
	for mode, totals in pairs(burst.raw) do
		for _, period in ipairs(SC.log_modes) do
			local value = SC.data[mode][period]
			value.In, value.Out = value.In - totals.In, value.Out - totals.Out
			record.data[mode][period].In, record.data[mode][period].Out = value.In, value.Out
		end
	end
	RecordMoneyChange(record, "MERCH", sales)
	RecordMoneyChange(record, "REPAIRS", -repair)
	vendorBurst = nil
	ClearRepairTracking()
	SC.ScheduleRefresh()
end

function SC.UpdateLog(explicitMode, recordedDelta, observedCash, moneyEvent)
	if not SC.data or (not worldActive and observedCash == nil) then return end
	SC.RollPeriods()
	SC.current_money = observedCash or GetMoney()
	Accountant_SaveData[SC.player].options.totalcash = SC.current_money
	Accountant_SaveData[SC.player].options.lastseen = Accountant_SaveData[SC.player].options.date
	local diff = SC.current_money - SC.last_money
	SC.last_money = SC.current_money
	if recordedDelta ~= nil then diff = recordedDelta end
	if diff == 0 then
		if moneyEvent and vendorBurst and vendorBurst.saleHint and vendorBurst.repair then
			vendorBurst.observedMoney = true
			ObserveVendorSales()
			ScheduleVendorBurst(vendorBurst)
		end
		return
	end

	local mode = explicitMode or SC.mode
	local mailMatches, burst, lootMatched
	if not explicitMode then
		local now = GetTime()
		PruneRepairTracking(now)
		-- Before our MERCHANT_SHOW fires, the merchant API can already
		-- report a repair vendor. This is essential for auto-repair addons.
		local vendorContext = (SC.could_repair or
			(CanMerchantRepair and CanMerchantRepair()) or
			(repairAttempt and repairClosedAt and now - repairClosedAt <= REPAIR_TIMEOUT))
		if vendorContext then
			burst = GetVendorBurst()
			if burst.saleHint then ObserveVendorSales() end
			if diff > 0 and burst.saleHint and not tradeExpected then mode = "MERCH" end
		end
		local matchesRepair = diff < 0 and RepairAmountMatches(-diff, vendorContext)
		if matchesRepair and not DeferredRepairMatch(-diff) then
			mode = "REPAIRS"
			ClearRepairTracking()
		elseif tradeExpected and now <= tradeExpires and diff == tradeExpected then
			mode = "TRADE"
			pendingMail = {}
			ClearRepairTracking()
		else
			mailMatches = MatchMailCollections(diff)
			if diff > 0 and moneyEvent and not mailMatches
				and (mode == "" or mode == "OTHER" or mode == "LOOT") then
				lootMatched = MatchLootReceipts(diff)
				if lootMatched or (mode == "" and lootGraceUntil and now <= lootGraceUntil) then mode = "LOOT" end
				if mode == "LOOT" then lootReceived, lootGraceUntil = true, nil end
			end
			-- Retain a recent merchant debit even before a RepairAllItems
			-- post-hook runs. Only explicit repair/quote evidence can move it.
			if diff < 0 and (repairAttempt or vendorContext) and
				(not repairPurchaseUntil or now > repairPurchaseUntil or repairAttempt) then
				repairCandidate = {
					amount = -diff, mode = SC.data[mode] and mode or "OTHER",
					expires = now + REPAIR_TIMEOUT, day = lastPeriodDay, observedAt = now,
					inRepairMode = InRepairMode and InRepairMode(), vendorContext = vendorContext, burst = burst,
				}
			elseif diff < 0 and not (repairCandidate and repairCandidate.scheduled) then
				repairCandidate = nil
			end
		end
		tradeExpected, tradeExpires = nil, nil
	end
	local record = Accountant_SaveData[SC.player]
	if mailMatches then
		if burst then vendorBurst = nil end
		for _, entry in ipairs(mailMatches) do
			RecordMoneyChange(record, entry.mode, entry.amount)
		end
	else
		RecordMoneyChange(record, mode, diff)
		if moneyEvent and not explicitMode and diff > 0 and not lootMatched
			and (mode == "LOOT" or not SC.data[mode] or mode == "OTHER") then
			local now = GetTime()
			PruneLootMoney(now)
			recentLootMoney[#recentLootMoney + 1] = {
				amount = diff, mode = mode == "LOOT" and "LOOT" or "OTHER",
				expires = now + LOOT_CONFIRM_TIMEOUT, day = lastPeriodDay, data = SC.data,
			}
		end
		if burst and (mode == "MERCH" or mode == "REPAIRS" or mode == "" or mode == "OTHER") then
			burst.observedMoney = burst.observedMoney or moneyEvent
			AddVendorChange(burst, mode, diff)
		elseif burst then
			vendorBurst = nil -- other transaction context in the same window
		end
	end
	if not explicitMode then ReclassifyRepairCandidate() end
	SC.ScheduleRefresh()
end

function SC.ReclassifyRepair(amount, from)
	if not SC.data[from] or from == "REPAIRS" then return end
	local record = Accountant_SaveData[SC.player]
	for _, mode in ipairs(SC.log_modes) do
		local spent = SC.data[from][mode]
		local repaired = SC.data.REPAIRS[mode]
		local move = math.min(amount, spent.Out)
		spent.Out, repaired.Out = spent.Out - move, repaired.Out + move
		record.data[from][mode].Out = spent.Out
		record.data.REPAIRS[mode].Out = repaired.Out
	end
	SC.ScheduleRefresh()
end

function SC.UpdateOther(old_gold, new_gold, sameMonth, sameYear)
--
-- Update the Accountant data based on the current gold versus the last saved gold
--
	local diff = new_gold - old_gold;
	if diff == 0 or diff == nil then
		return;
	end

	local mode = "OTHER"
	local out_str = " since last session."
	if diff >0 then
		for key,logmode in next,SC.log_modes do
			if logmode ~= "Session" and (logmode ~= "Month" or sameMonth) and (logmode ~= "Year" or sameYear) then
				SC.data[mode][logmode].In = SC.data[mode][logmode].In + diff;
				Accountant_SaveData[Accountant.player]["data"][mode][logmode].In = SC.data[mode][logmode].In;
			end
		end
		SC.Print(_G["GREEN_FONT_COLOR_CODE"].."Gained ".._G["FONT_COLOR_CODE_CLOSE"]
			..SC.NiceCash(diff, false, false)..out_str)

	elseif diff < 0 then
		diff = diff * -1;
		for key,logmode in next,SC.log_modes do
			if logmode ~= "Session" and (logmode ~= "Month" or sameMonth) and (logmode ~= "Year" or sameYear) then
				SC.data[mode][logmode].Out = SC.data[mode][logmode].Out + diff;
				Accountant_SaveData[Accountant.player]["data"][mode][logmode].Out = SC.data[mode][logmode].Out;
			end
		end
		SC.Print(_G["RED_FONT_COLOR_CODE"].."Lost ".._G["FONT_COLOR_CODE_CLOSE"]
			..SC.NiceCash(diff, false, false)..out_str)
	end

	-- should only be on login but just in case we start using it elsewhere
	SC.ScheduleRefresh()
end

function SC.Tab_OnClick(self)
--
-- Switch tabs on the Accountant window on user request (click)
--
	SC.current_tab = self:GetID();
	SC.characterPage = 1
	PlaySound("841");
	SC.OnShow();
end

function SC.ShowTotalLDB()
--
-- show or hide the total on the LDB button based on the user selection
-- for that character.
--
	if(Accountant_SaveData[SC.Button_makename()]["options"].showtotal) then
		Accountant_SaveData[SC.Button_makename()]["options"].showtotal = false
	else
		Accountant_SaveData[SC.Button_makename()]["options"].showtotal = true
	end
	SC:LDB_Update()
end

function SC.hidelogin()
         if (Accountant_SaveData[SC.Button_makename()]["options"].hidelogin) then
					 Accountant_SaveData[SC.Button_makename()]["options"].hidelogin = false
			 	else
			 		Accountant_SaveData[SC.Button_makename()]["options"].hidelogin = true
   end
	 return
end

--
-- This routime is used by Titan Panel Accountant.
-- Others are welcome to use it as well.
--
-- logmode = the mode from log_modes.
--   session, week, ...
-- all_t0ons = is a boolean to return the gold
--   of the character being played
--   or all characters on the server the user is logged into
--
-- <return> = is a string consisting of
--    <logmode> - the shortened version from log_modes_short
--    <gold> - output of NiceNetCash
--

function Accountant_GetCurrentBal(logmode, all_toons)
	local options = Accountant_SaveData and Accountant_SaveData[SC.player] and Accountant_SaveData[SC.player].options
	if not options or not SC.data then return "" end
	SC.RollPeriods()
	local index = type(logmode) == "number" and logmode or SC.TableContainsValue(SC.log_modes, logmode)
	index = index or options.showbuttontotalselect or 1
	local mode = SC.log_modes[index] or "Session"
	local totalIn, totalOut = SC.GetDetailForToons(mode, false, all_toons or SC.current_tab == 5)
	local cash = totalIn - totalOut
	mode = SC.log_modes_short[index] or SC.log_modes_short[1]

	return
	   "|cFFFFFF00"..mode..FONT_COLOR_CODE_CLOSE
      .." "..SC.NiceCash(cash, true, true)
end
