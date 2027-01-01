-- Run from the addon directory: lua tests/regressions.lua
-- Mocked retail API/event tests. These do not replace testing in a WoW client.
local function eq(actual, expected, description)
    assert(actual == expected, description.." (expected "..tostring(expected)..", got "..tostring(actual)..")")
end
local now = os.time({year=2026, month=12, day=28, hour=12, min=0, sec=0})
local clock, money, bank, quote = 100, 100000, 200000, 1000
local tradeIn, tradeOut, repairMode = 0, 0, false
local timers, hooks, options, categories = {}, {}, {}, {}
local notifiedCategory, popup, minimapShown, compartment, openedCategory, tooltipText, tooltipOwner
function date(fmt, stamp) return os.date(fmt or "%m/%d/%y", stamp or now) end
function time(t) return t and os.time(t) or now end
function GetTime() return clock end
function GetMoney() return money end
function GetRealmName() return "Silvermoon" end
C_AutoComplete = {GetAutoCompleteRealms=function() return {"Connected Realm"} end}
function UnitName() return "Hero" end
function UnitFactionGroup() return "Alliance" end
function GetPlayerTradeMoney() return tradeOut end
function GetTargetTradeMoney() return tradeIn end
function GetRepairAllCost() return quote, quote > 0 end
function CanMerchantRepair() return true end
function InRepairMode() return repairMode end
function RepairAllItems(guildBankRepair) hooks.RepairAllItems(guildBankRepair) end
function BuyMerchantItem(index, quantity) hooks.BuyMerchantItem(index, quantity) end
function BuybackItem(index) hooks.BuybackItem(index) end
function hooksecurefunc(name, callback, tableCallback)
    if type(name)=="table" then hooks[callback]=tableCallback else hooks[name]=callback end
end
local buyback, saleItems = {}, {}
function GetNumBuybackItems() return #buyback end
function GetBuybackItemInfo(index)
    local item=buyback[index]
    if item then return item.link, 123, item.price, item.count end
end
function GetBuybackItemLink(index) return buyback[index] and buyback[index].link end
C_Container = {
    GetContainerItemInfo=function(_,slot)
        local item=saleItems[slot]
        if item then return {hyperlink=item.link, stackCount=item.count} end
    end,
    UseContainerItem=function(bag,slot) hooks.UseContainerItem(bag,slot) end,
}
C_MerchantFrame = {SellAllJunkItems=function() hooks.SellAllJunkItems() end}
C_Item = {GetItemInfo=function(link)
    for _, item in pairs(saleItems) do
        if item.link==link then return nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,item.price end
    end
end}
-- Mock the runtime GlobalStrings exposed by Retail, not addon translations.
AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
AUCTION_OUTBID_MAIL_SUBJECT = "Outbid on %s"
AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
AUCTION_REMOVED_MAIL_SUBJECT = "Auction canceled: %s"
AUCTION_WON_MAIL_SUBJECT = "Auction won: %s"
AUCTION_INVOICE_MAIL_SUBJECT = "Sale Pending: %s"
CONSORTIUM_CANCEL_MAIL_SUBJECT_FMT = "Order Canceled: %s"
CONSORTIUM_REJECT_MAIL_SUBJECT_FMT = "Order Declined: %s"
CONSORTIUM_EXPIRE_MAIL_SUBJECT_FMT = "Order Expired: %s"
CONSORTIUM_FULFILL_MAIL_SUBJECT_FMT = "Order Filled: %s"
CONSORTIUM_AUTO_FULFILL_MAIL_SUBJECT_FMT = "Order Sent: %s"
local inbox = {}
function GetInboxNumItems() error("mail classification must not scan the inbox") end
function GetInboxHeaderInfo(index)
    local m=inbox[index]
    if not m then return end
    return nil,nil,m.sender or "System",m.subject,m.amount,0,nil,nil,nil,nil,nil,m.canReply
end
function GetInboxInvoiceInfo(index) return inbox[index] and inbox[index].invoice end
function TakeInboxMoney(index) hooks.TakeInboxMoney(index) end
function AutoLootMailItem(index) hooks.AutoLootMailItem(index) end
C_Bank = {FetchDepositedMoney=function() return bank end}
C_AddOns = {GetAddOnMetadata=function(_, field) return field end}
C_Timer = {After=function(_, callback) table.insert(timers, callback) end}
local function flush()
    local iterations = 0
    while #timers > 0 do
        iterations = iterations + 1
        assert(iterations < 10, "timer loop")
        local pending = timers
        timers = {}
        clock = clock + 0.1
        for _, callback in ipairs(pending) do callback() end
    end
end
function SetTime(year, month, day)
    now = os.time({year=year, month=month, day=day, hour=12, min=0, sec=0})
end

-- Locale and addon libraries.
local L, broker = {}, nil
local lib = {
    ["AceAddon-3.0"]={NewAddon=function(_, addon) return addon end},
    ["AceLocale-3.0"]={NewLocale=function() return L end, GetLocale=function() return L end},
    ["AceConfigDialog-3.0"]={AddToBlizOptions=function(_, id, label, parent)
        local panel = {scripts={}}
        function panel:HookScript(event, callback) self.scripts[event]=callback end
        table.insert(categories,{id=id,label=label,parent=parent,panel=panel})
        return panel, 100 + #categories
    end},
    ["AceConfig-3.0"]={RegisterOptionsTable=function(_, name, value) options[name] = value end},
    ["AceConfigRegistry-3.0"]={NotifyChange=function(_, category) notifiedCategory=category end},
    ["LibDBIcon-1.0"]={Show=function() minimapShown=true end, Hide=function() minimapShown=false end},
    ["LibDataBroker-1.1"]={NewDataObject=function(_, _, object) broker=object; return object end},
}
function LibStub(name) return assert(lib[name], name) end
dofile("Locale/enUS.lua")
for key, value in pairs(L) do if value == true then L[key]=key end end
setmetatable(L, {__index=function(_, key) error("Missing locale key: "..key) end})

-- Minimal frame mock, with the addon window's visibility tracked independently.
local methods = {}
function methods:SetText(text) self.text = text end
function methods:GetText() return self.text or "" end
function methods:SetChecked(value) self.checked=value end
function methods:GetChecked() return self.checked end
function methods:SetEnabled(value) self.enabled=value end
function methods:Show()
    local changed=not self.shown
    self.shown=true
    if changed and self.scripts and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function methods:Hide()
    local changed=self.shown
    self.shown=false
    if changed and self.scripts and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:SetShown(value) if value then self:Show() else self:Hide() end end
function methods:UnregisterEvent(event) if self.events then self.events[event]=nil end end
function methods:IsMouseOver() return self.mouseOver or false end
function methods:SetMinMaxValues(min,max) self.range={min,max} end
function methods:SetValue(value)
    if self.value==value then return end
    self.value=value
    if self.scripts and self.scripts.OnValueChanged then self.scripts.OnValueChanged(self,value) end
end
function methods:GetValue() return self.value end
function methods:SetThumbTexture() self.thumb=setmetatable({},getmetatable(self)) end
function methods:GetThumbTexture() return self.thumb end
function methods:SetScript(event,callback) self.scripts=self.scripts or {}; self.scripts[event]=callback end
function methods:IsShown() return self.shown or false end
methods.IsVisible = methods.IsShown
function methods:GetPoint() return "TOPLEFT", UIParent, "TOPLEFT", 400, -104 end
function methods:RegisterEvent(event) self.events=self.events or {}; self.events[event]=true end
for _, method in ipairs({"SetWidth","ClearAllPoints","SetPoint","SetSize","SetFrameStrata","SetClampedToScreen","SetBackdrop","EnableMouse","EnableMouseWheel","SetOrientation","SetValueStep","SetObeyStepOnDrag","SetHighlightTexture","SetMultiLine","SetFontObject","SetAutoFocus","SetScrollChild","HighlightText","SetFocus","StartMoving","StopMovingOrSizing"}) do methods[method]=function() end end
local function frame() return setmetatable({}, {__index=methods}) end
function methods:CreateFontString()
    local region=frame()
    self.createdFontStrings=self.createdFontStrings or {}
    table.insert(self.createdFontStrings,region)
    return region
end
function methods:SetSize(w,h) self.size={w,h} end
function methods:SetWidth(w) self.width=w end
function methods:SetPoint(...) self.point={...} end
function methods:SetJustifyH(value) self.justifyH=value end
function methods:SetJustifyV(value) self.justifyV=value end
function methods:SetWordWrap(value) self.wordWrap=value end
function getglobal(name) return _G[name] end
function CreateFrame() return frame() end
UIParent=frame()
UISpecialFrames={}
BACKDROP_TOAST_12_12={}
ChatFontNormal={}
tinsert=table.insert
AccountantFrame=frame()
for _, name in ipairs({"Source","In","Out","TitleText","TotalIn","TotalInValue","TotalOut","TotalOutValue","TotalFlow","TotalFlowValue","TotalWarband","TotalWarbandValue","MoneyTotal","MoneyTotalValue","Extra","ExtraValue","CacheBox","CacheAmount","CacheAmountGold","CacheAmountSilver","CacheAmountCopper","CacheUpdate","AllianceToggleButton","AllianceToggleButtonText","HordeToggleButton","HordeToggleButtonText","AllRealmsToggleButton","AllRealmsToggleButtonText","CharacterPage","CharacterPrevious","CharacterNext"}) do _G["AccountantFrame"..name]=frame() end
for _, name in ipairs({"Gold","Silver","Copper"}) do
    _G["AccountantFrameCacheAmount"..name].Denomination=frame()
end

for i=1,15 do
    _G["AccountantFrameRow"..i]=frame()
    for _, field in ipairs({"Title","In","Out"}) do _G["AccountantFrameRow"..i..field]=frame() end
end
function methods:SetBackdropColor(...) self.backdropColor={...} end
function methods:SetBackdropBorderColor(...) self.borderColor={...} end
function methods:SetTextColor(...) self.textColor={...} end
function methods:GetID() return self.id end
for i=1,7 do
    local tab=frame()
    tab.id=i
    tab.Label=frame()
    _G["AccountantFrameTab"..i]=tab
end
Accountant_CharDropDown=frame()
Accountant_CharDropDown.Label=frame()
Accountant_CharDropDown:Show()
Accountant_CharSearch=frame()
Accountant_CharSearch.Instructions=frame()
function Accountant_CharSearch:ClearFocus() self.focus=false end
function Accountant_CharSearch:SetText(text)
    self.text=text
    if Accountant and Accountant.CharacterSearch_OnTextChanged then
        Accountant.CharacterSearch_OnTextChanged(self,false)
    end
end
function Accountant_CharSearch:Hide()
    local wasShown=self.shown
    self.shown=false
    if wasShown and Accountant and Accountant.CharacterSearch_OnHide then Accountant.CharacterSearch_OnHide() end
end
local function typeCharacterSearch(text)
    Accountant_CharSearch.focus=true
    Accountant_CharSearch.text=text
    Accountant.CharacterSearch_OnTextChanged(Accountant_CharSearch,true)
end
-- WoW provides this UTF-8 case-insensitive comparator; exercise the non-ASCII
-- search path with a representative accented character in the mock.
function strcmputf8i(a,b)
    local function fold(s) return s:lower():gsub("Ä","ä") end
    return fold(a)==fold(b) and 0 or 1
end
local function picker() return assert(Accountant_CharDropDown.accountantPicker,"character picker created") end
local function selectDropdownCharacter(key)
    Accountant.CharDropDown_Open()
    local menu=picker()
    for i, entry in ipairs(menu.entries) do
        if entry.value==key then
            menu.slider:SetValue(math.max(0,math.min(i-1,#menu.entries-12)))
            local row=menu.rows[i-menu.offset]
            assert(row and row:IsShown() and row.entry.value==key,"selection uses visible private row")
            row.scripts.OnClick(row)
            return
        end
    end
    error("Character not in dropdown: "..key)
end
function PlaySound() end
DEFAULT_CHAT_FRAME={AddMessage=function() end}
StaticPopupDialogs={}
function StaticPopup_Show(which, first, second, data)
    popup={which=which,first=first,second=second,data=data}
end
local function acceptPopup()
    assert(popup,"expected an open confirmation")
    local confirmed=popup
    popup=nil
    StaticPopupDialogs[confirmed.which].OnAccept(nil,confirmed.data)
end
local function cancelPopup()
    assert(popup,"expected an open confirmation")
    local cancelled=popup
    popup=nil
    StaticPopupDialogs[cancelled.which].OnCancel(nil,cancelled.data)
end

AddonCompartmentFrame={RegisterAddon=function(_, addon) compartment=addon end}
Settings={OpenToCategory=function(id) openedCategory=id end}
SettingsPanel={GetAllCategories=function()
    return {{GetName=function() return "Accountant" end, GetID=function() return 101 end}}
end}
GameTooltip={
    SetOwner=function(_, owner) tooltipOwner=owner end,
    SetText=function(_, value) tooltipText=value end,
    Show=function() end,
}
FONT_COLOR_CODE_CLOSE="|r"
GREEN_FONT_COLOR_CODE="|cff00ff00"
RED_FONT_COLOR_CODE="|cffff0000"
strfind=string.find
strsub=string.sub
format=string.format
COPPER_PER_GOLD=10000
COPPER_PER_SILVER=100

dofile("AccountantData.lua")
dofile("Accountant.lua")
local SC=Accountant
local function record(balance, faction, seen, amount)
    return {options={totalcash=balance, faction=faction or "Alliance", date=seen, weekstart=1, dateweek="12/27/26"},
            data={LOOT={Total={In=amount or 100,Out=0},Day={In=50,Out=0},Week={In=60,Out=0},Session={In=20,Out=0}}}}
end
Accountant_SaveData={
    ["Silvermoon-Hero"]=record(money,"Alliance","12/28/26",5000),
    ["ConnectedRealm-Hero"]=record(5000,"Horde","12/25/26"),
    ["NotSilvermoon-Hero"]=record(2500,"Alliance","12/28/26"),
    ["Other-Hero"]=record(2500,"Alliance","12/28/26"),
}
Accountant_SaveData["Other-Hero"].options.date="2026-12-28"
Accountant_SaveData["Other-Hero"].options.dateweek="2026-12-27"
local player=Accountant_SaveData["Silvermoon-Hero"]
SC.RegisterEvents(AccountantFrame)
SC.OnEvent("ACCOUNT_MONEY") -- early event must be ignored
SC.OnEvent("UNIT_NAME_UPDATE","player") -- name may be known before money is safe
eq(SC.got_name,false,"early name update does not initialize transient balance")
SC.OnEvent("PLAYER_ENTERING_WORLD")
flush()
eq(player.data.LOOT.Total.In,5000,"existing lifetime amount retained")
eq(player.data.LOOT.Day.In,50,"current day history retained")
eq(player.data.LOOT.Week.In,60,"current week history retained")
eq(player.data.LOOT.Session.In,0,"session reset")
eq(player.data.LOOT.Month.In,0,"no false monthly backfill")
eq(player.data.LOOT.Year.In,0,"no false yearly backfill")
eq(player.options.coinicons,true,"upgrade defaults to coin icons")
local defaultCash=SC.NiceCash(12345,true,false)
assert(defaultCash:find("UI%-GoldIcon") and defaultCash:find("UI%-SilverIcon") and defaultCash:find("UI%-CopperIcon"),"all three denominations default to icons")
for _, amount in ipairs({12345,-12345,0}) do
    local formatted, raw=SC.NiceCash(amount,true,true)
    eq(raw,amount,"signed formatting preserves the raw amount")
    assert(formatted:match("|t|r$"),"signed icon amounts have no trailing padding")
end
eq(Accountant_SaveData["ConnectedRealm-Hero"].data.LOOT.Day.In,0,"stale alt's day reset")
eq(Accountant_SaveData["ConnectedRealm-Hero"].options.lastseen,"2026-12-25","alt last seen preserved in ISO")
eq(player.options.date,"2026-12-28","numeric legacy day normalized to ISO")
eq(player.options.dateweek,"2026-12-27","numeric legacy week normalized to ISO")
eq(Accountant_SaveData["Other-Hero"].data.LOOT.Day.In,50,"existing ISO day retained")
eq(Accountant_SaveData["Other-Hero"].data.LOOT.Week.In,60,"existing ISO week retained")
eq(Accountant_SaveData["Other-Hero"].legacyPeriodBackup,nil,"ISO dates do not trigger legacy archive")
eq(SC.GetCashForAllToons(false),105000,"connected character included; overlapping realm names excluded")
eq(SC.CharacterLabel("Silvermoon-Hero"),"Hero-Silvermoon","name-realm display")
eq(SC.CharacterLabel("ConnectedRealm-Hero"),"Hero-ConnectedRealm","same name remains distinguished by realm")
SC.CharDropDown_Setup()
eq(picker().entries[2].text,"Hero-ConnectedRealm","dropdown labels use name-realm")
eq(picker().entries[2].value,"ConnectedRealm-Hero","dropdown preserves legacy selection key")
eq(picker().entries[1].value,SC.AllDropdown,"all chars remains first")
eq(picker().slider:IsShown(),false,"small lists are not forced to scroll")
-- The label preference is account-wide, changes immediately, and never
-- changes the backing keys or realm-then-name sort order.
Accountant_Options = {legacyPreference="keep"}
-- Settings navigation has exactly four pages, with one Characters page.
eq(#categories,4,"four settings pages")
eq(categories[1].label,"Accountant","general root category")
eq(categories[2].label,"Minimap & Data Broker","broker category")
eq(categories[3].label,"Characters","one character category")
eq(categories[4].label,"Data & Reporting","reporting category")
eq(options["Accountant Main"].name,"General","general group title")
-- All settings shortcuts open the registered root category, not a child.
local cog=frame()
SC.SettingsButton_OnEnter(cog)
eq(tooltipOwner,cog,"cog tooltip owner")
eq(tooltipText,"Open Accountant settings","cog tooltip")
AccountantFrame:Show()
SC.OpenSettings()
eq(openedCategory,101,"cog opens Accountant root")
eq(AccountantFrame:IsShown(),false,"ledger cannot obscure settings")
openedCategory=nil
broker.OnClick(nil,"RightButton")
eq(openedCategory,101,"minimap right-click opens root")
openedCategory=nil
compartment.func(nil,{buttonName="RightButton"})
eq(openedCategory,101,"compartment right-click opens root")
SC.OptionsCategoryID=nil
openedCategory=nil
SC.OpenSettings()
eq(openedCategory,101,"legacy AceConfig fallback opens root")
SC.OptionsCategoryID=101

local general=options["Accountant Main"].args
-- Support is a boxed General section after About, not a saved setting.
do
    local support=general.confsupport
    eq(support.name,"Support","support group title")
    eq(support.type,"group","support group")
    eq(support.inline,true,"inline support box")
    assert(support.order>general.confinfodesc.order,"support follows About")
    local help=support.args.confsupportdesc
    eq(help.name,"For support, bug reports or feature requests, please raise an issue on GitHub. Copy the address below into your browser.","support wording unchanged with short locale key")
    local url=support.args.confsupporturl
    eq(url.type,"input","support URL is copyable")
    eq(url.width,"full","support URL fits settings")
    eq(url.get(),"https://github.com/tfmonk/Accountant/issues","correct support URL")
    url.set(nil,"https://example.com")
    eq(url.get(),"https://github.com/tfmonk/Accountant/issues","URL cannot be changed")
    eq(player.options.confsupporturl,nil,"support does not write a preference")
end
-- Cache inputs keep raw values separate from denomination labels. Switching
-- icons with the window open must not discard an unsubmitted amount.
do
    local gold, silver, copper=AccountantFrameCacheAmountGold, AccountantFrameCacheAmountSilver, AccountantFrameCacheAmountCopper
    local fields={gold,silver,copper}
    local names={"Gold","Silver","Copper"}
    local focused, highlighted, shift
    local previousShift=IsShiftKeyDown
    IsShiftKeyDown=function() return shift end
    for _,field in ipairs(fields) do
        field.SetFocus=function(self) focused=self end
        field.HighlightText=function(self) highlighted=self end
    end
    SC.CacheFocusNext(gold)
    eq(focused,silver,"Tab moves to silver")
    eq(highlighted,silver,"Tab selects the next value")
    SC.CacheFocusNext(copper)
    eq(focused,gold,"Tab cycles from copper to gold")
    shift=true
    SC.CacheFocusNext(gold)
    eq(focused,copper,"Shift-Tab cycles backward")
    IsShiftKeyDown=previousShift
    for _,field in ipairs(fields) do
        field.SetFocus=nil
        field.HighlightText=nil
    end
    local oldCache=player.options.cachebox
    local oldSelection, oldTab=SC.show_toons,SC.current_tab
    local wasVisible=AccountantFrame:IsVisible()
    for i,field in ipairs(fields) do
        assert(field.Denomination:GetText():find("UI-"..names[i].."Icon",1,true),"initial cache icons")
    end
    SC.show_toons=SC.player
    SC.current_tab=1
    AccountantFrame:Show()
    SC.ShowValues()
    gold:SetText("123")
    silver:SetText("45")
    copper:SetText("67")
    eq(SC.CacheGetCopper(),1234567,"cache converts numeric inputs to raw copper")
    general.confcoinicons.set(nil,false)
    for i,field in ipairs(fields) do
        eq(field.Denomination:GetText(),names[i]:sub(1,1):lower(),"cache letter updates immediately")
    end
    eq(gold:GetText(),"123","pending gold text preserved")
    eq(silver:GetText(),"45","pending silver text preserved")
    eq(copper:GetText(),"67","pending copper text preserved")
    eq(player.options.cachebox,oldCache,"style change does not save pending cache")
    general.confcoinicons.set(nil,true)
    for i,field in ipairs(fields) do
        assert(field.Denomination:GetText():find("UI-"..names[i].."Icon",1,true),"cache icon restored")
    end
    eq(SC.CacheGetCopper(),1234567,"icons do not change input values")
    SC.CacheBoxUpdate()
    eq(player.options.cachebox,1234567,"Update saves only the numeric amount")
    SC.CacheSetCopper(0)
    eq(SC.CacheGetCopper(),0,"empty inputs represent zero")
    player.options.cachebox=oldCache
    SC.show_toons,SC.current_tab=oldSelection,oldTab
    if not wasVisible then AccountantFrame:Hide() end
    SC.ShowValues()
    -- Preference also updates labels while Cache Box is hidden.
    general.confcoinicons.set(nil,false)
    eq(gold.Denomination:GetText(),"g","hidden cache gets letter preference")
    general.confcoinicons.set(nil,true)
    assert(gold.Denomination:GetText():find("UI-GoldIcon",1,true),"hidden cache restores icon")
end

eq(general.confcoinicons.get(),true,"coin icon setting on by default")
-- All five summary rows use six reusable, independent number/suffix regions.
local summaryAnchors={AccountantFrameTotalInValue,AccountantFrameTotalOutValue,
    AccountantFrameTotalFlowValue,AccountantFrameTotalWarbandValue,AccountantFrameMoneyTotalValue}
local function currencyRegions(anchor)
    local regions={}
    for _, region in ipairs(AccountantFrame.createdFontStrings or {}) do
        if region.point and region.point[2]==anchor then
            regions[region.point[4]]=region
        end
    end
    return regions
end
local function plain(region)
    return (region:GetText():gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))
end
local function verifySummaryAnchors(anchor)
    local regions=currencyRegions(anchor)
    local count=0
    for _,r in pairs(regions) do count=count+1 end
    eq(count,6,"six independent denomination fields")
    for x,w in pairs({[-91]=89,[-78]=12,[-52]=24,[-39]=12,[-13]=24,[0]=12}) do
        local r=assert(regions[x],"missing denomination region")
        eq(r.point[1],"RIGHT","region right anchor")
        eq(r.point[3],"RIGHT","summary common right edge")
        eq(r.point[5],0,"same baseline")
        eq(r.size[1],w,"fixed denomination width")
        eq(r.size[2],12,"fixed denomination height")
        eq(r.justifyH,"RIGHT","digits and suffixes right justified")
        eq(r.wordWrap,false,"no text wrap")
    end
    return regions
end
for i,anchor in ipairs(summaryAnchors) do
    SC.SetSummaryCash(anchor,123456789,true)
    local row=verifySummaryAnchors(anchor)
    eq(plain(row[-91]),"+ 12,345","gold number and sign")
    eq(plain(row[-52]),"67","silver number")
    eq(plain(row[-13]),"89","copper number")
    assert(row[-78]:GetText():find("UI%-GoldIcon"),"gold suffix independent")
    assert(row[-39]:GetText():find("UI%-SilverIcon"),"silver suffix independent")
    assert(row[0]:GetText():find("UI%-CopperIcon"),"copper suffix independent")
    SC.SetSummaryCash(anchor,-117950,true)
    eq(plain(row[-91]),"- 11","negative amount keeps same gold position")
    eq(plain(row[-52]),"79","net loss silver stays in column")
    eq(plain(row[-13]),"50","net loss copper stays in column")
    SC.SetSummaryCash(anchor,99,true)
    eq(row[-91]:GetText(),"","no stale gold")
    eq(row[-78]:GetText(),"","no stale gold icon")
    eq(row[-39]:GetText(),"","no stale silver icon")
    eq(plain(row[-13]),"+ 99","small signed amount in copper field")
    SC.SetSummaryCash(anchor,0)
    eq(plain(row[-13]),"0","zero amount uses same copper field")
    SC.SetSummaryCash(anchor,nil)
    for _,r in pairs(row) do eq(r:GetText(),"","hidden summary row clears every region") end
end
general.confcoinicons.set(nil,false)
eq(player.options.coinicons,false,"explicit letters preference saved")
for _,anchor in ipairs(summaryAnchors) do
    SC.SetSummaryCash(anchor,12345)
    local row=verifySummaryAnchors(anchor)
    eq(plain(row[-78]),"g","letter gold fixed position")
    eq(plain(row[-39]),"s","letter silver fixed position")
    eq(plain(row[0]),"c","letter copper fixed position")
    eq(plain(row[-13]),"45","letter mode retains numeric copper value")
end
local letters=SC.NiceCash(12345,true,false)
assert(not letters:find("Icon",1,true) and letters:find("1g",1,true) and letters:find("23s",1,true) and letters:find("45c",1,true),"switching off icons restores letters")
for _, amount in ipairs({12345,-12345,0}) do
    local formatted=SC.NiceCash(amount,true,true)
    assert(formatted:match("c|r$"),"signed letter amounts have no trailing padding")
end
general.confcoinicons.set(nil,true)
eq(general.confcoinicons.get(),true,"coin icons can be restored")
-- Compact currency layout in both monetary columns: exact same positions
-- for large, small, missing and zero amounts, in both display modes.
do
    local expected = {[-86]=74,[-73]=12,[-52]=19,[-39]=12,[-18]=19,[-5]=12}
    for i=1,15 do
        for _, field in ipairs({"In","Out"}) do
            local anchor = _G["AccountantFrameRow"..i..field]
            SC.SetTableCash(anchor, 367928926)
            local regions = currencyRegions(anchor)
            local count=0
            for x,r in pairs(regions) do
                count=count+1
                eq(r.size[1],expected[x],"table number/suffix has fixed width")
                eq(r.point[1],"RIGHT","table amount right anchored")
                eq(r.point[3],"RIGHT","table amount uses cell edge")
                eq(r.point[5],0,"table amount centered vertically")
                eq(r.justifyH,"RIGHT","table digits right justified")
                assert(x-r.size[1]>=-163 and x<=-5,"amount fits narrower All Chars cell")
            end
            eq(count,6,"six currency fields per table cell")
            eq(plain(regions[-86]),"36,792","large gold total")
            eq(plain(regions[-52]),"89","silver aligned")
            eq(plain(regions[-18]),"26","copper aligned")
            assert(regions[-73]:GetText():find("UI%-GoldIcon"),"table icon mode")
            SC.SetTableCash(anchor,30)
            eq(plain(regions[-18]),"30","copper-only amount stays in copper column")
            for _,x in ipairs({-86,-73,-52,-39}) do eq(regions[x]:GetText(),"","no stale denominations") end
            SC.SetTableCash(anchor,0)
            for _,r in pairs(regions) do eq(r:GetText(),"","zero transaction remains blank") end
            SC.SetTableCash(anchor,0,true)
            eq(plain(regions[-18]),"0","zero character balance is displayed")
            SC.SetTableCash(anchor,nil)
            for _,r in pairs(regions) do eq(r:GetText(),"","clear all amount regions") end
        end
    end
    general.confcoinicons.set(nil,false)
    SC.SetTableCash(AccountantFrameRow1In,12345)
    local regions=currencyRegions(AccountantFrameRow1In)
    eq(plain(regions[-73]),"g","letter mode stays at gold edge")
    eq(plain(regions[-39]),"s","letter mode stays at silver edge")
    eq(plain(regions[-5]),"c","letter mode stays at copper edge")
    general.confcoinicons.set(nil,true)
    SC.SetTableCash(AccountantFrameRow1In,nil)
end
local brokerDisplay=options["Accountant Minimap"].args.display
assert(brokerDisplay.type=="group" and brokerDisplay.inline==true,"broker options use boxed inline layout")
local brokerOptions=brokerDisplay.args
eq(brokerOptions.toggleminimapbuttonSelect.type,"select","reporting period uses standard dropdown")
eq(brokerOptions.toggleminimapbuttonSelect.width,"full","reporting dropdown matches start of week")
eq(brokerOptions.periodnote.type,"description","reporting dropdown has consistent inline help")
eq(brokerOptions.periodnote.order,brokerOptions.toggleminimapbuttonSelect.order+1,"help immediately below dropdown")
local charOptions=options["Accountant Characters"].args
local reportOptions=options["Accountant Data Reporting"].args
assert(not general.confrealmfirst and not general.confallrealms and not general.confexport and not general.confshowtotal,"moved controls not duplicated")
assert(not options["Accountant Toon Merge"] and not options["Accountant Toon Remove"] and not options["Accountant Week Start"] and not options["Accountant Reset"],"obsolete subcategories removed")
assert(charOptions.display.args.confallrealms and charOptions.remove.args.deltoon and charOptions.merge.args.mergetoon,"all character-related controls in one category")
assert(reportOptions.reporting.args.weekstartselect and reportOptions.reporting.args.confexport and reportOptions.reset.args.reset,"reporting, export and clear data together")
SC.db={profile={minimap={hide=false}}}
brokerOptions.toggleminimapbutton.set(nil,false)
eq(player.options.showbutton,false,"minimap visibility saved by new page")
eq(SC.db.profile.minimap.hide,true,"minimap hidden")
eq(minimapShown,false,"minimap icon hidden")
brokerOptions.toggleminimapbutton.set(nil,true)
eq(minimapShown,true,"minimap icon shown")
brokerOptions.confshowtotal.set(nil,true)
eq(player.options.showtotal,true,"broker balance option moved")
brokerOptions.confshowtotal.set(nil,false)
brokerOptions.toggleminimapbuttonmoney.set(nil,true)
eq(player.options.showbuttontotal,true,"minimap tooltip option uses existing saved key")
brokerOptions.toggleminimapbuttonmoney.set(nil,false)
local period=brokerOptions.toggleminimapbuttonSelect
eq(period.values()[4],"Month","reporting period order matches tabs")
period.set(nil,4)
eq(player.options.showbuttontotalselect,5,"month uses legacy saved index")
period.set(nil,5)
eq(player.options.showbuttontotalselect,6,"year uses legacy saved index")
period.set(nil,6)
eq(player.options.showbuttontotalselect,4,"total uses legacy saved index")
eq(period.get(),6,"saved total ID maps to displayed position")
period.set(nil,1)
local realmFirst = charOptions.display.args.confrealmfirst
eq(realmFirst.get(),false,"name-realm is the default")
local savedSelection=SC.show_toons
realmFirst.set(nil,true)
eq(realmFirst.get(),true,"realm-first toggle enabled")
eq(Accountant_Options.realmFirst,true,"saved account-wide preference")
eq(Accountant_Options.legacyPreference,"keep","other account options preserved")
eq(SC.CharacterLabel("Silvermoon-Hero"),"Silvermoon-Hero","realm-first label")
eq(picker().entries[2].text,"ConnectedRealm-Hero","realm-first dropdown label")
eq(picker().entries[2].value,"ConnectedRealm-Hero","selection value unchanged")
eq(SC.show_toons,savedSelection,"selected character unchanged")
SC.current_tab=5
AccountantFrame:Show()
SC.ShowValues()
eq(AccountantFrameRow1Title.text,"ConnectedRealm-Hero","realm-first list label")
eq(AccountantFrameRow1.characterKey,"ConnectedRealm-Hero","ordered row key unchanged")
assert(SC.ExportText():find("Silvermoon%-Hero\tLOOT"),"export uses chosen label")
realmFirst.set(nil,false)
eq(AccountantFrameRow1Title.text,"Hero-ConnectedRealm","visible list updates when toggled back")
eq(AccountantFrameRow1.characterKey,"ConnectedRealm-Hero","sort order not affected by toggle")
eq(SC.CharacterLabel("Silvermoon-Hero"),"Hero-Silvermoon","toggle returns to default")
AccountantFrame:Hide()
SC.current_tab=1

eq(AccountantFrameTab6.Label.text,"Month","month label")
eq(AccountantFrameTab7.Label.text,"Year","year label")
SC.Tab_OnClick(AccountantFrameTab6)
eq(SC.current_tab,6,"click month retains persisted ID")
eq(AccountantFrameOut:GetText(),"Expenditure","singular expenditure column heading")
eq(AccountantFrameTotalOut:GetText(),"Expenditure:","singular expenditure summary label")
eq(AccountantFrameMoneyTotal:GetText(),"Total Gold:","total gold colon has no extra spacing")
eq(AccountantFrameTab6.borderColor[1],1,"selected tab gets gold border")
eq(AccountantFrameExtra:GetText(),"Tracking since:","partial month label")
eq(AccountantFrameExtraValue:GetText(),"2026-12-28","partial month tracking date")
SC.Tab_OnClick(AccountantFrameTab7)
eq(AccountantFrameExtra:GetText(),"Tracking since:","partial year label")
eq(AccountantFrameExtraValue:GetText(),"2026-12-28","partial year tracking date")
SC.Tab_OnClick(AccountantFrameTab3)
eq(AccountantFrameExtra:GetText(),"Week Start:","week start label")
eq(AccountantFrameExtraValue:GetText(),player.options.dateweek,"week start date")
local dateOption=reportOptions.reporting.args.dateformatselect
eq(dateOption.get(),1,"ISO date display default")
local isoExport=SC.ExportText()
assert(isoExport:find("\tDay\t50\t0\t2026-12-28\t",1,true),"export uses full ISO day")
assert(isoExport:find("\tMonth\t0\t0\t2026-12-01\t",1,true),"export uses full ISO month start")
assert(isoExport:find("\tYear\t0\t0\t2026-01-01\t",1,true),"export uses full ISO year start")
dateOption.set(nil,2)
eq(Accountant_Options.dateDisplayFormat,2,"account-wide UK date format preference")
SC.ShowValues()
eq(AccountantFrameExtraValue:GetText(),"27/12/2026","UK week start display")
SC.Tab_OnClick(AccountantFrameTab6)
eq(AccountantFrameExtraValue:GetText(),"28/12/2026","UK tracking-since display")
SC.Tab_OnClick(AccountantFrameTab5)
eq(AccountantFrameRow1Out:GetText(),"25/12/2026","UK last-seen date in All Chars")
for _,r in pairs(currencyRegions(AccountantFrameRow1Out)) do eq(r:GetText(),"","date replaces currency cleanly") end
dateOption.set(nil,3)
SC.ShowValues()
eq(AccountantFrameRow1Out:GetText(),"12/25/2026","US last-seen date in All Chars")
SC.Tab_OnClick(AccountantFrameTab7)
eq(AccountantFrameExtraValue:GetText(),"12/28/2026","US tracking-since display")
eq(SC.ExportText(),isoExport,"display format does not change exported dates or totals")
eq(player.options.date,"2026-12-28","display changes do not mutate stored day")
eq(player.options.dateweek,"2026-12-27","display changes do not mutate stored week")
eq(player.data.LOOT.Week.In,60,"display changes do not reset weekly data")
eq(SC.FormatDate("2024-02-29"),"02/29/2024","leap day displayed")
eq(SC.FormatDate("2023-02-29"),"","invalid date not fabricated")
dateOption.set(nil,1)
SC.Tab_OnClick(AccountantFrameTab4)
eq(SC.current_tab,4,"total keeps legacy ID")
eq(AccountantFrameTab6.borderColor[1],0.36,"old tab deselected")
eq(AccountantFrameExtra:GetText(),"","total clears period label")
eq(AccountantFrameExtraValue:GetText(),"","total clears period date")
SC.SetAllRealms(true)
eq(SC.GetCashForAllToons(false),110000,"all realms totals")
selectDropdownCharacter("ConnectedRealm-Hero")
eq(SC.GetCashForToons(),5000,"same name on different realm selected by full key")
selectDropdownCharacter(SC.AllDropdown)
SC.SetAllRealms(false)
for i=1,65 do
    Accountant_SaveData[string.format("Silvermoon-Alt%02d",i)]=record(1000,"Alliance","12/28/26")
end
SC.RollPeriods(true)
SC.SetAllRealms(true)
eq(#picker().entries,70,"all realms character menu includes every saved character plus All Chars")
eq(picker().slider:IsShown(),true,"long menu uses bounded private scrolling")
eq(picker().entries[1].value,SC.AllDropdown,"all chars stays first in long menu")
SC.CharDropDown_Open()
eq(#picker().rows,12,"private menu creates exactly twelve reusable rows")
eq(picker().size[2],248,"long menu height is bounded")
for i,row in ipairs(picker().rows) do
    eq(row.point[5],-4-(i-1)*20,"each row has a distinct vertical anchor")
    eq(row.size[2],20,"row height is fixed")
    eq(row.entry,picker().entries[i],"initial row binding")
end
picker().scripts.OnMouseWheel(picker(),-1)
eq(picker().offset,3,"mouse wheel scrolls three entries")
eq(picker().rows[1].entry,picker().entries[4],"scroll updates first visible row")
picker().slider:SetValue(1000)
eq(picker().offset,#picker().entries-12,"scroll clamps to last page")
eq(picker().rows[12].entry,picker().entries[#picker().entries],"last character visible without overlap")
picker().scripts.OnEvent(picker())
eq(picker():IsShown(),false,"outside click closes popup")
SC.CharDropDown_Open()
SC.CharDropDown_Toggle()
eq(picker():IsShown(),false,"toggle closes popup")
SC.CharDropDown_Open()
Accountant_CharSearch.mouseOver=true
picker().scripts.OnEvent(picker())
eq(picker():IsShown(),true,"clicking search does not dismiss picker")
Accountant_CharSearch.mouseOver=false
SC.OnHide()
eq(picker():IsShown(),false,"closing Accountant dismisses picker")
eq(picker().events.GLOBAL_MOUSE_DOWN,nil,"closed picker stops listening to global clicks")
eq(picker().entries[#picker().entries].value,"Silvermoon-Hero","last character remains selectable")
selectDropdownCharacter("Silvermoon-Alt65")
eq(SC.show_toons,"Silvermoon-Alt65","last page character selected via menu data")
eq(SC.show_toons,"Silvermoon-Alt65","dropdown selected label updated")
typeCharacterSearch("  ALT6 silvermoon  ")
eq(picker():IsShown(),true,"typing opens private results")
eq(#picker().entries,7,"case-insensitive search matches name and realm words")
eq(picker().slider:IsShown(),false,"short filtered results are compact")
eq(picker().entries[2].value,"Silvermoon-Alt60","search retains realm-then-name ordering")
eq(SC.show_toons,"Silvermoon-Alt65","typing leaves current character selected")
typeCharacterSearch("connected")
eq(#picker().entries,2,"realm-only search matches connected realm")
eq(picker().entries[2].value,"ConnectedRealm-Hero","realm search uses legacy key")
eq(Accountant_CharDropDown.Label:GetText(),"Alt65-Silvermoon","selection label retained when hidden by search")
typeCharacterSearch("not-present[%")
eq(#picker().entries,2,"All Chars plus no-results notice")
eq(picker().entries[2].text,"No matching characters","literal special characters safe")
eq(picker().rows[2].enabled,false,"no results notice cannot be selected")
eq(picker().rows[3]:IsShown(),false,"unused rows hidden after filtering")
eq(SC.show_toons,"Silvermoon-Alt65","no results do not change selection")
typeCharacterSearch("hero-other")
eq(picker().entries[2].value,"Other-Hero","name-realm search works")
selectDropdownCharacter("Other-Hero")
eq(Accountant_CharSearch:GetText(),"","selection clears filter")
eq(Accountant_CharDropDown.Label:GetText(),"Hero-Other","selection label updated")
SC.CharDropDown_Open()
eq(#picker().entries,70,"reopening after selection shows all characters")
eq(SC.show_toons,"Other-Hero","cross-realm character selected")
SC.SetAllRealms(false)
eq(SC.show_toons,SC.AllDropdown,"disabling all realms clears an out-of-scope selection")
eq(SC.show_toons,SC.AllDropdown,"filtered selection label updated")
eq(#picker().entries,68,"realm filter still applies to long menu")
eq(picker().slider:IsShown(),true,"a long single-realm menu also scrolls")
typeCharacterSearch("Other")
eq(picker().entries[2].text,"No matching characters","search cannot bypass realm filter")
SC.CharacterSearch_OnEscape()
eq(Accountant_CharSearch:GetText(),"","escape clears search")
eq(picker():IsShown(),false,"escape closes results")
Accountant_SaveData["Silvermoon-Älpha"]=record(0,"Alliance","12/28/26")
typeCharacterSearch("älP")
eq(picker().entries[2].value,"Silvermoon-Älpha","accented names match case-insensitively")
Accountant_SaveData["Silvermoon-Älpha"]=nil
SC.SetRealmFirst(true)
typeCharacterSearch("Alt01-Silver")
eq(picker().entries[2].value,"Silvermoon-Alt01","search accepts name-realm even with realm-first display")
eq(picker().entries[2].text,"Silvermoon-Alt01","results respect display format")
SC.SetRealmFirst(false)
SC.current_tab=5
SC.ShowValues()
eq(SC.GetCashForAllToons(false),170000,"65 extra characters do not zero the totals")
eq(AccountantFrameCharacterPage.text,"1 / 5","first page")
eq(Accountant_CharSearch:IsShown(),false,"search hidden on all chars ledger")
eq(Accountant_CharSearch:GetText(),"","switching tabs clears search")
eq(AccountantFrameRow1Title.text,"Hero-ConnectedRealm","sort by realm first")
eq(AccountantFrameRow2Title.text,"Alt01-Silvermoon","then by character name")
eq(AccountantFrameRow3Title.text,"Alt02-Silvermoon","stable alphabetic name order")
SC.ChangeCharacterPage(4)
eq(AccountantFrameCharacterPage.text,"5 / 5","last page")
eq(AccountantFrameCharacterNext.enabled,false,"last page next button disabled")
eq(AccountantFrameRow8Title.text,"","unused last page row cleared")
for _,r in pairs(currencyRegions(AccountantFrameRow8In)) do eq(r:GetText(),"","unused page balance cleared") end
for i=1,15 do
    for _,r in pairs(currencyRegions(_G["AccountantFrameRow"..i.."Out"])) do
        eq(r:GetText(),"","All Chars date cell has no stale expenditure")
    end
end
local lastPageCharacter = AccountantFrameRow1.characterKey
SC.SelectCharacterRow(AccountantFrameRow1)
eq(SC.show_toons,lastPageCharacter,"select a character directly from paginated rows")
selectDropdownCharacter(SC.AllDropdown)
SC.current_tab=1
SC.ShowValues()
eq(AccountantFrameCharacterPage:IsShown(),false,"page controls hidden outside character tab")
do
    local _,_,amounts=SC.GetDetailForToons(SC.TabMode(),true)
    for key,amount in pairs(amounts) do
        local idx=SC.data[key].InPos
        for _,field in ipairs({"In","Out"}) do
            local anchor=_G["AccountantFrameRow"..idx..field]
            eq(anchor:GetText(),"","ledger replaces single-string currency")
            local regions=currencyRegions(anchor)
            if amount[field]~=0 then
                local _,_,_,_,copper=SC.NiceCash(amount[field],true,false)
                eq(tonumber(plain(regions[-18])),copper,"ledger draws the correct copper digits")
            else
                for _,r in pairs(regions) do eq(r:GetText(),"","empty ledger rows clear old values") end
            end
        end
    end
end

-- Rapid player money changes must never be netted together or recorded twice.
flush()
local updates=0
local update=SC.LDB_Update
SC.LDB_Update=function(self) updates=updates+1; update(self) end
local function change(delta) money=money+delta; SC.OnEvent("PLAYER_MONEY") end
SC.OnEvent("MERCHANT_SHOW")
change(-500)
SC.OnEvent("MERCHANT_CLOSED")
SC.OnEvent("LOOT_OPENED")
change(800)
eq(player.data.MERCH.Session.Out,500,"merchant expense recorded immediately")
eq(player.data.LOOT.Session.In,800,"loot increase recorded immediately")
eq(#timers,1,"one refresh for burst")
AccountantFrame:Show()
flush()
eq(updates,1,"visible window and LDB refresh once")
eq(player.data.LOOT.Month.In,800,"new monthly data")
eq(player.data.LOOT.Year.In,800,"new yearly data")
AccountantFrame:Hide()

SC.OnEvent("TRADE_SHOW")
tradeIn,tradeOut=600,0
SC.OnEvent("TRADE_ACCEPT_UPDATE",1,0) -- local player accepts first
SC.OnEvent("TRADE_CLOSED")
change(600)
eq(player.data.TRADE.Session.In,600,"accepted incoming trade after frame close")
SC.OnEvent("TRADE_SHOW")
tradeIn,tradeOut=0,300
SC.OnEvent("TRADE_ACCEPT_UPDATE",1,1)
change(-300)
SC.OnEvent("TRADE_CLOSED")
eq(player.data.TRADE.Session.Out,300,"accepted outgoing trade before frame close")
SC.OnEvent("TRADE_SHOW")
tradeIn,tradeOut=300,0
SC.OnEvent("TRADE_ACCEPT_UPDATE",1,1)
SC.OnEvent("TRADE_REQUEST_CANCEL")
SC.OnEvent("TRADE_CLOSED")
change(300)
eq(player.data.TRADE.Session.In,600,"cancelled trade does not misclassify later payment")
eq(player.data.OTHER.Session.In,300,"unrelated income remains unknown")
flush()

-- Repair-all with personal gold should classify even when the window closes first.
quote=1000
SC.OnEvent("MERCHANT_SHOW")
RepairAllItems()
SC.OnEvent("MERCHANT_CLOSED")
change(-1000)
eq(player.data.REPAIRS.Session.Out,1000,"repair all personal cost")
eq(player.data.MERCH.Session.Out,500,"repair not counted as purchase")
SC.OnEvent("MERCHANT_SHOW")
RepairAllItems() -- no personal debit, guild pays
quote=0
SC.OnEvent("UPDATE_INVENTORY_DURABILITY")
clock=clock+3
change(-120)
eq(player.data.REPAIRS.Session.Out,1000,"guild repair not counted as personal spending")
eq(player.data.MERCH.Session.Out,620,"normal purchase after expired repair")
-- Single item repair: money can arrive before durability update.
quote=400
SC.OnEvent("MERCHANT_UPDATE")
repairMode=true
change(-100)
quote=300
SC.OnEvent("UPDATE_INVENTORY_DURABILITY")
eq(player.data.REPAIRS.Session.Out,1100,"confirmed single item repair after gold event")
eq(player.data.MERCH.Session.Out,620,"reclassification does not double count")
-- Durability can arrive before money too.
quote=200
SC.OnEvent("UPDATE_INVENTORY_DURABILITY")
change(-100)
eq(player.data.REPAIRS.Session.Out,1200,"confirmed single item repair before gold event")
repairMode=false
SC.OnEvent("MERCHANT_CLOSED")
flush()

SC.OnEvent("BANKFRAME_OPENED")
change(-1000)
bank=bank+1000
SC.OnEvent("ACCOUNT_MONEY")
flush()
eq(player.data.BANK.Session.Out,0,"deposit is internal transfer")
eq(player.options.totalcash,money,"balance still updated")
bank=bank-700
SC.OnEvent("ACCOUNT_MONEY")
change(700)
flush()
eq(player.data.BANK.Session.In,0,"withdrawal is internal transfer")
change(-200) -- bank tab purchase
flush()
eq(player.data.BANK.Session.Out,200,"bank fee recorded")
SC.OnEvent("BANKFRAME_CLOSED")
bank=bank+900
SC.OnEvent("ACCOUNT_MONEY")
flush()
eq(player.data.BANK.Session.Out,200,"account money outside a bank does not record phantom fees")

-- Bank updates can be separated by more than the initial coalescing timer.
local function bankTimerFrame()
    local pending = timers
    timers = {}
    clock = clock + 0.1
    for _, callback in ipairs(pending) do callback() end
end
do
    local bankOut, bankIn = player.data.BANK.Session.Out, player.data.BANK.Session.In
    SC.OnEvent("BANKFRAME_OPENED")
    change(-1500)
    bankTimerFrame()
    eq(player.data.BANK.Session.Out,bankOut,"wallet-first deposit not prematurely booked")
    bank=bank+1500
    SC.OnEvent("ACCOUNT_MONEY")
    flush()
    eq(player.data.BANK.Session.Out,bankOut,"delayed deposit is neutral")
    bank=bank-600
    SC.OnEvent("ACCOUNT_MONEY")
    bankTimerFrame()
    change(600)
    flush()
    eq(player.data.BANK.Session.In,bankIn,"delayed bank-first withdrawal is neutral")
    -- A transfer plus a genuine bank fee should only record the fee.
    change(-1200)
    bankTimerFrame()
    bank=bank+1000
    SC.OnEvent("ACCOUNT_MONEY")
    flush()
    bankOut=bankOut+200
    eq(player.data.BANK.Session.Out,bankOut,"delayed transfer plus genuine fee")
    -- Closing between the two observations must not lose the transfer.
    change(-750)
    bankTimerFrame()
    SC.OnEvent("BANKFRAME_CLOSED")
    bank=bank+750
    SC.OnEvent("ACCOUNT_MONEY")
    flush()
    eq(player.data.BANK.Session.Out,bankOut,"wallet-first deposit with immediate bank closure")
    SC.OnEvent("BANKFRAME_OPENED")
    bank=bank-500
    SC.OnEvent("ACCOUNT_MONEY")
    bankTimerFrame()
    SC.OnEvent("BANKFRAME_CLOSED")
    change(500)
    flush()
    eq(player.data.BANK.Session.In,bankIn,"bank-first withdrawal with immediate bank closure")
    -- A real bank fee remains a fee even if no account-money event follows.
    SC.OnEvent("BANKFRAME_OPENED")
    change(-45)
    bankTimerFrame()
    SC.OnEvent("BANKFRAME_CLOSED")
    flush()
    bankOut=bankOut+45
    eq(player.data.BANK.Session.Out,bankOut,"unmatched fee survives bank closure and timeout")
    -- A stale bank timer must not affect a new bank interaction, or
    -- swallow an unrelated gain after the old bank is closed.
    SC.OnEvent("BANKFRAME_OPENED")
    change(-30)
    bankTimerFrame()
    SC.OnEvent("BANKFRAME_CLOSED")
    SC.OnEvent("QUEST_COMPLETE")
    local questIn=player.data.QUEST.Session.In
    change(99)
    flush()
    eq(player.data.QUEST.Session.In,questIn+99,"unrelated gain after bank close retains category")
    eq(player.data.BANK.Session.Out,bankOut+30,"closed bank fee recorded once")
    SC.OnEvent("BANKFRAME_OPENED")
    change(-80)
    bank=bank+80
    SC.OnEvent("ACCOUNT_MONEY")
    SC.OnEvent("BANKFRAME_CLOSED")
    SC.OnEvent("BANKFRAME_OPENED")
    flush()
    eq(player.data.BANK.Session.Out,bankOut+30,"stale bank timer cannot record a new fee")
    SC.OnEvent("BANKFRAME_CLOSED")
    flush()
end

-- Date rollovers while still logged in.
local lifetime=player.data.LOOT.Total.In
SetTime(2027,1,1)
SC.OnEvent("LOOT_OPENED")
change(900)
eq(player.data.LOOT.Day.In,900,"day rolls before recording")
eq(player.data.LOOT.Month.In,900,"month rolls before recording")
eq(player.data.LOOT.Year.In,900,"year rolls before recording")
eq(player.data.LOOT.Total.In,lifetime+900,"rollovers preserve lifetime")
eq(player.data.LOOT.Week.In,60+800+900,"week crossing calendar year stays intact")
SetTime(2027,1,4)
change(50)
eq(player.data.LOOT.Week.In,50,"week rolls even when player skipped boundary day")
eq(player.data.LOOT.Month.In,950,"month retained across weekly rollover")
SC.current_tab=6
SC.ShowValues()
eq(SC.TabMode(),"Month","monthly tab ID")
eq(AccountantFrameExtra:GetText(),"Period start:","full month label")
eq(AccountantFrameExtraValue:GetText(),"2027-01-01","full month start date")
SC.current_tab=7
SC.ShowValues()
eq(SC.TabMode(),"Year","yearly tab ID")
eq(AccountantFrameExtra:GetText(),"Period start:","full year label")
eq(AccountantFrameExtraValue:GetText(),"2027-01-01","full year start date")
SC.current_tab=5
eq(SC.TabMode(),nil,"legacy all chars tab ID preserved")
SC.ShowValues()
eq(AccountantFrameExtra:GetText(),"","all chars clears period label for pagination")
eq(AccountantFrameMoneyTotal:GetText(),"Total Gold:","All Chars total gold colon has no extra spacing")
eq(AccountantFrameExtraValue:GetText(),"","all chars clears period date for pagination")
-- Grid dividers anchor to the right edge of each cell. Both layouts must
-- keep the header and all 15 cells at identical widths.
for _, tab in ipairs({5, 1, 2, 3, 6, 7, 4, 5}) do
    SC.current_tab=tab
    SC.SetLabels()
    local expected = tab == 5 and {205,163,120} or {140,174,174}
    for col, field in ipairs({"Title","In","Out"}) do
        local headField = field == "Title" and "Source" or field
        eq(_G["AccountantFrame"..headField].width, expected[col], "grid header width on tab "..tab)
        for row=1,15 do
            eq(_G["AccountantFrameRow"..row..field].width, expected[col], "grid cell width on tab "..tab)
        end
    end
end
SC.ShowValues()

for i=1,3 do
    for _,r in pairs(currencyRegions(summaryAnchors[i])) do
        eq(r:GetText(),"","All Chars clears hidden income, expenditure and net rows")
    end
end
assert(currencyRegions(AccountantFrameMoneyTotalValue)[0]:GetText()~="","All Chars retains total")
SC.current_tab=1

-- Broker settings affect the display, not raw currency totals.
player.options.showtotal=true
player.options.showbrokerprofit=false
player.options.brokergoldonly=true
player.options.coinicons=true
SC:LDB_Update()
assert(broker.text:find("UI%-GoldIcon"),"broker gold uses icons")
assert(not broker.text:find("SilverIcon",1,true),"broker hides silver")
assert(not broker.text:find("Sess",1,true),"broker hides session profit")
local _, raw, gold, silver, copper=SC.NiceCash(12345,true,true,true)
eq(raw,12345,"formatting leaves raw copper unchanged")
eq(gold,1,"gold split")
eq(silver,23,"silver split")
eq(copper,45,"copper split")
local export = SC.ExportText()
assert(export:find("Hero%-Silvermoon\tLOOT\tMonth\t950\t0"),"export includes actual period data")
assert(export:find("Character\tCategory\tPeriod",1,true),"export includes header")
SC.ShowExport()
eq(SC.exportEdit.text,export,"export box contains TSV")

SC.LeftButton_OnClick()
eq(AccountantFrame:IsShown(),true,"keybind toggle opens addon")
SC.LeftButton_OnClick()
eq(AccountantFrame:IsShown(),false,"keybind toggle closes addon")
eq(BINDING_NAME_ACCOUNTANTTOG,"Toggle Accountant","binding has usable display name")
assert(AccountantFrame.events.TRADE_CLOSED and AccountantFrame.events.TRADE_ACCEPT_UPDATE,"trade event registration")
-- Leaving/reloading can return zero despite a positive wallet balance.
-- Preserve the last valid balance and never record a corresponding false gain.
local liveMoney, liveBank = money, bank
local unknownIn, unknownOut = player.data.OTHER.Total.In, player.data.OTHER.Total.Out
money=0
SC.OnEvent("PLAYER_LEAVING_WORLD")
eq(player.options.current_tab,1,"save current tab on leaving world")
eq(player.options.totalcash,liveMoney,"logout preserves last live balance")
eq(player.data.OTHER.Total.Out,unknownOut,"logout zero is not an expense")
SC.OnEvent("PLAYER_MONEY")
SC.OnEvent("ACCOUNT_MONEY")
SC.OnEvent("UNIT_NAME_UPDATE","player")
eq(player.options.totalcash,liveMoney,"late events cannot overwrite balance")
flush()
money=liveMoney
SC.OnEvent("PLAYER_ENTERING_WORLD")
eq(player.data.OTHER.Total.In,unknownIn,"entering world does not invent matching revenue")
eq(player.data.OTHER.Total.Out,unknownOut,"entering world does not invent matching expense")
-- A real money event immediately before logout must still settle correctly.
SC.OnEvent("BANKFRAME_OPENED")
local bankOut=player.data.BANK.Total.Out
money,bank=liveMoney-100,liveBank+100
SC.OnEvent("PLAYER_MONEY")
SC.OnEvent("ACCOUNT_MONEY")
money,bank=0,0 -- simulate APIs shutting down before the scheduled settlement
SC.OnEvent("PLAYER_LEAVING_WORLD")
eq(player.options.totalcash,liveMoney-100,"settle bank from last live observation")
eq(player.data.BANK.Total.Out,bankOut,"pending internal transfer is not an expense")
eq(player.data.OTHER.Total.Out,unknownOut,"bank logout does not invent Unknown expenditure")
flush()
money,bank=liveMoney-100,liveBank+100
SC.OnEvent("PLAYER_ENTERING_WORLD")
eq(player.data.OTHER.Total.In,unknownIn,"bank reload does not invent Unknown revenue")
-- Zero is valid while playing: don't hide actual transactions that empty the wallet.
SC.OnEvent("MERCHANT_SHOW")
local realBeforeZero=money
local merchantOut=player.data.MERCH.Total.Out
money=0
SC.OnEvent("PLAYER_MONEY")
eq(player.options.totalcash,0,"real zero balance retained in active world")
eq(player.data.MERCH.Total.Out,merchantOut+realBeforeZero,"real expenditure to zero is tracked")
money=realBeforeZero
SC.OnEvent("PLAYER_MONEY")
SC.OnEvent("MERCHANT_CLOSED")
flush()
-- Management choices must be fresh on every settings visit and action.
Accountant_SaveData["ARealm-DeleteMe"]=record(100,"Alliance","01/04/27",5)
Accountant_SaveData["ARealm-Source"]=record(200,"Alliance","01/04/27",20)
Accountant_SaveData["ARealm-Target"]=record(300,"Alliance","01/04/27",30)
SC.RollPeriods(true)
SC.UtilToonDropDownList(true)
local remove=charOptions.remove.args
local merge=charOptions.merge.args
local function index(key) return SC.TableContainsValue(SC.AllToons,key) end
local function selectCharacters(removeKey)
    remove.deltoonlist.set(nil,index(removeKey or "ARealm-DeleteMe"))
    merge.mergetoonfromlist.set(nil,index("ARealm-Source"))
    merge.mergetoontolist.set(nil,index("ARealm-Target"))
end
local function assertBlank(reason)
    eq(remove.deltoonlist.get(),nil,reason..": remove blank")
    eq(merge.mergetoonfromlist.get(),nil,reason..": source blank")
    eq(merge.mergetoontolist.get(),nil,reason..": destination blank")
    eq(remove.deltoon.disabled(),true,reason..": remove disabled")
    eq(merge.mergetoon.disabled(),true,reason..": merge disabled")
end
local characterPanel=categories[3].panel
assertBlank("initial settings")
selectCharacters()
characterPanel.scripts.OnHide(characterPanel)
assertBlank("leaving character settings")
selectCharacters()
characterPanel.scripts.OnShow(characterPanel)
assertBlank("reopening native character settings")
selectCharacters()
SC.OpenSettings()
assertBlank("reopening settings from cog")
selectCharacters()
broker.OnClick(nil,"RightButton")
assertBlank("reopening settings from minimap")
selectCharacters()
compartment.func(nil,{buttonName="RightButton"})
assertBlank("reopening settings from compartment")

remove.deltoonlist.set(nil,index(SC.player))
eq(remove.deltoon.disabled(),true,"cannot remove logged-in character")
merge.mergetoonfromlist.set(nil,index("ARealm-Source"))
merge.mergetoontolist.set(nil,index("ARealm-Source"))
eq(merge.mergetoon.disabled(),true,"cannot merge character into itself")
selectCharacters()
eq(merge.mergetoon.disabled(),false,"valid merge enabled")
eq(remove.deltoon.disabled(),false,"valid removal enabled")

-- Cancellation must leave all three choices blank and preserve the data.
remove.deltoon.func()
eq(popup.which,"ACCOUNTANT_REMOVE_CHARACTER","removal requests native confirmation")
eq(popup.data,"ARealm-DeleteMe","confirmation carries character key, not list index")
assertBlank("remove request")
cancelPopup()
assertBlank("cancelled removal")
assert(Accountant_SaveData["ARealm-DeleteMe"],"cancelled removal preserves data")

selectCharacters()
merge.mergetoon.func()
eq(popup.which,"ACCOUNTANT_MERGE_CHARACTERS","merge requests native confirmation")
assertBlank("merge request")
cancelPopup()
assertBlank("cancelled merge")
eq(Accountant_SaveData["ARealm-Target"].data.LOOT.Total.In,30,"cancelled merge does not change totals")

-- Confirmations use captured keys, even after dropdowns have been cleared.
selectCharacters()
remove.deltoon.func()
assert(Accountant_SaveData["ARealm-DeleteMe"],"no data deleted until confirmation")
local removal=popup
assertBlank("remove pending")
remove.deltoon.func()
merge.mergetoon.func()
eq(popup,removal,"disabled actions cannot replace pending confirmation")
-- Even if someone selects other characters while a confirmation is open,
-- confirmation still uses the original key and resets the boxes again.
selectCharacters("ARealm-Source")
acceptPopup()
eq(Accountant_SaveData["ARealm-DeleteMe"],nil,"confirmed character removed")
assert(Accountant_SaveData["ARealm-Source"],"changing dropdown does not change removal target")
assertBlank("confirmed removal")

selectCharacters("ARealm-Source")
merge.mergetoon.func()
eq(popup.which,"ACCOUNTANT_MERGE_CHARACTERS","merge requests native confirmation")
eq(popup.data.from,"ARealm-Source","confirmation source key")
eq(popup.data.to,"ARealm-Target","confirmation destination key")
assertBlank("merge pending")
eq(Accountant_SaveData["ARealm-Target"].data.LOOT.Total.In,30,"no merge before confirmation")
selectCharacters("ARealm-Target")
merge.mergetoontolist.set(nil,index(SC.player))
acceptPopup()
eq(Accountant_SaveData["ARealm-Target"].data.LOOT.Total.In,50,"confirmed merge uses captured destination")
eq(Accountant_SaveData["ARealm-Source"].data.LOOT.Total.In,20,"merge retains source as before")
eq(notifiedCategory,"Accountant Characters","management page refreshed")
assertBlank("confirmed merge")
merge.mergetoon.func()
eq(popup,nil,"repeat click cannot merge again without fresh selections")
eq(Accountant_SaveData["ARealm-Target"].data.LOOT.Total.In,50,"no accidental repeat merge")
reportOptions.reset.args.reset.func()
eq(popup.which,"ACCOUNTANT_RESET","clear all data retains confirmation")
eq(player.data.LOOT.Month.In,950,"clear does not execute without confirmation")
popup=nil
flush()
-- Some legacy WoW clients stored only the first eight characters of date().
-- Verify a real-world format change does not wipe matching weekly balances,
-- and that ambiguous data remains recoverable even after a normal rollover.
SetTime(2026,12,28) -- Monday, with a Wednesday-start week
local legacy = record(1000,"Alliance","Mon Dec ",20000)
legacy.options.weekstart=4
legacy.options.dateweek="Wed Dec "
legacy.data.LOOT.Week={In=900,Out=300}
local stale = record(1000,"Alliance","Sat Mar ",20000)
stale.options.weekstart=4
stale.options.dateweek="Wed Mar "
stale.data.LOOT.Week={In=400,Out=800}
Accountant_SaveData["LegacyRealm-Current"]=legacy
Accountant_SaveData["LegacyRealm-Stale"]=stale
SC.RollPeriods(true)
eq(legacy.options.date,"2026-12-28","legacy day marker normalized")
eq(legacy.options.dateweek,"2026-12-23","legacy Wednesday week marker normalized")
eq(legacy.options.lastseen,"","ambiguous last-seen date is not fabricated")
eq(legacy.options.legacyLastSeen,"Mon Dec ","ambiguous last-seen marker preserved separately")
eq(legacy.data.LOOT.Day.In,50,"matching legacy day retained")
eq(legacy.data.LOOT.Week.In,900,"matching legacy weekly income retained")
eq(legacy.data.LOOT.Week.Out,300,"matching legacy weekly spending retained")
eq(legacy.data.LOOT.Total.In,20000,"weekly migration does not change lifetime totals")
eq(legacy.data.LOOT.Month.In,0,"weekly migration does not invent monthly data")
eq(legacy.legacyPeriodBackup.dateweek,"Wed Dec ","original ambiguous weekly marker archived")
eq(legacy.legacyPeriodBackup.data.LOOT.Week.In,900,"original matching week archived")
eq(stale.data.LOOT.Week.In,0,"old legacy week not counted as current")
eq(stale.data.LOOT.Week.Out,0,"old legacy expenses not counted as current")
eq(stale.legacyPeriodBackup.data.LOOT.Week.Out,800,"old legacy week retained in backup")
eq(stale.legacyPeriodBackup.data.LOOT.Day.In,50,"old legacy day retained in backup")
SC.RollPeriods(true)
eq(legacy.data.LOOT.Week.In,900,"migration is idempotent")
SetTime(2026,12,30) -- next Wednesday, same month and legacy prefix
SC.RollPeriods(true)
eq(legacy.data.LOOT.Week.In,0,"normalized date rolls over even in same month")
eq(legacy.legacyPeriodBackup.data.LOOT.Week.In,900,"archive survives future rollover")
-- Reinitializing saved data must not overwrite an explicit false preference.
player.options.coinicons=false
SC.LoadSavedData()
eq(player.options.coinicons,false,"explicit letters preference survives loading")
assert(not SC.NiceCash(12345,true,false):find("Icon",1,true),"letters stay enabled after reinitializing")
-- Repair-all guild fallback and event-order regressions. A repair is
-- personal expenditure only if there is an actual matching wallet debit.
do
    local function expense(mode) return player.data[mode].Total.Out end
    local repairs, merchants, unknown=expense("REPAIRS"),expense("MERCH"),expense("OTHER")
    local function open(cost)
        quote=cost
        SC.OnEvent("MERCHANT_SHOW")
    end
    local function close()
        SC.OnEvent("MERCHANT_CLOSED")
        flush()
    end
    -- Debit and reduced quote arrive before RepairAllItems' post-hook.
    open(1000)
    change(-350)
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    RepairAllItems(true)
    close()
    repairs=repairs+350
    eq(expense("REPAIRS"),repairs,"guild fallback debit before hook reclassified")
    eq(expense("MERCH"),merchants,"pre-hook debit is not double counted")
    -- Quote changes before the wallet event; only part was personal gold.
    open(800)
    RepairAllItems(true)
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    SC.OnEvent("UPDATE_INVENTORY_DURABILITY")
    change(-250)
    close()
    repairs=repairs+250
    eq(expense("REPAIRS"),repairs,"partial personal debit after guild repair and quote update")
    eq(expense("MERCH"),merchants,"partial debit removed from merchants")
    -- Money arrives before quote confirmation and the window closes quickly.
    open(600)
    RepairAllItems(true)
    change(-120)
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    close()
    repairs=repairs+120
    eq(expense("REPAIRS"),repairs,"partial debit reclassified after quote update")
    eq(expense("MERCH"),merchants,"partial money-first repair not double counted")
    open(450)
    RepairAllItems(true)
    SC.OnEvent("MERCHANT_CLOSED")
    change(-450)
    flush()
    repairs=repairs+450
    eq(expense("REPAIRS"),repairs,"full personal fallback after merchant closes")
    eq(expense("OTHER"),unknown,"late repair not left as unknown")
    -- A guild repair paid entirely by the guild has no personal expenditure.
    open(500)
    RepairAllItems(true)
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    flush()
    eq(expense("REPAIRS"),repairs,"fully guild-funded repair records no expense")
    BuyMerchantItem(1,1)
    change(-500)
    close()
    merchants=merchants+500
    eq(expense("MERCH"),merchants,"same-price purchase after guild repair stays merchant")
    eq(expense("REPAIRS"),repairs,"purchase cannot consume guild repair expectation")
    open(700)
    RepairAllItems(true)
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    change(-700) -- money event before purchase post-hook
    BuybackItem(1)
    close()
    merchants=merchants+700
    eq(expense("MERCH"),merchants,"purchase post-hook cancels pending same-price repair candidate")
    eq(expense("REPAIRS"),repairs,"no false personal repair from same-price buyback")
    open(300)
    change(-300)
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    RepairAllItems(false)
    close()
    repairs=repairs+300
    eq(expense("REPAIRS"),repairs,"ordinary personal repair money before post-hook")
    eq(expense("MERCH"),merchants,"prior merchant spending preserved")
    -- Failed guild repair with another unrelated purchase must not move it.
    open(900)
    RepairAllItems(true)
    BuyMerchantItem(1,1)
    change(-200)
    close()
    merchants=merchants+200
    eq(expense("MERCH"),merchants,"failed repair followed by normal purchase")
    eq(expense("REPAIRS"),repairs,"failed repair records no repair expense")
    eq(player.options.totalcash,money,"wallet unaffected by repair reclassification")
end
-- Auto-repair addons may run their MERCHANT_SHOW handler before ours.
do
    local function expense(mode) return player.data[mode].Total.Out end
    local repairs, merchants, unknown = expense("REPAIRS"), expense("MERCH"), expense("OTHER")
    local function close()
        SC.OnEvent("MERCHANT_CLOSED")
        flush()
    end
    -- A different vendor's old quote must not constrain the new auto-repair.
    quote=950
    SC.OnEvent("MERCHANT_SHOW")
    close()
    clock=clock+3
    quote=0
    RepairAllItems(false) -- other addon's handler, before Accountant opens
    SC.OnEvent("MERCHANT_SHOW")
    change(-340)
    close()
    repairs=repairs+340
    eq(expense("REPAIRS"),repairs,"opening auto-repair with already-zero quote")
    eq(expense("MERCH"),merchants,"unquoted auto-repair not merchant expenditure")
    -- The debit itself may already have occurred before our post-hook
    -- and before our MERCHANT_SHOW callback.
    clock=clock+3
    quote=0
    change(-270)
    RepairAllItems(false)
    SC.OnEvent("MERCHANT_SHOW")
    close()
    repairs=repairs+270
    eq(expense("REPAIRS"),repairs,"auto-repair debit before hook and merchant handler")
    eq(expense("OTHER"),unknown,"pre-opening debit moved from unknown")
    -- The reverse handler order also happens: our merchant handler sees
    -- no quote, but an explicit repair request follows in the same opening.
    clock=clock+3
    quote=0
    SC.OnEvent("MERCHANT_SHOW")
    RepairAllItems(false)
    change(-210)
    close()
    repairs=repairs+210
    eq(expense("REPAIRS"),repairs,"auto-repair after our merchant handler with no quote")
    -- Guild fallback when the original quote never became visible.
    clock=clock+3
    quote=0
    RepairAllItems(true)
    SC.OnEvent("MERCHANT_SHOW")
    change(-180)
    close()
    repairs=repairs+180
    eq(expense("REPAIRS"),repairs,"opening guild auto-repair records personal debit")
    eq(expense("MERCH"),merchants,"all observed opening repair debits classified")
    -- Known quote and partial guild debit but no quote-change event before close.
    clock=clock+3
    quote=800
    RepairAllItems(true)
    SC.OnEvent("MERCHANT_SHOW")
    change(-150)
    close()
    repairs=repairs+150
    eq(expense("REPAIRS"),repairs,"early guild auto-repair partial personal debit")
    -- No debit means no personal expense; normal purchases must not steal
    -- the provisional unquoted repair match regardless of event ordering.
    clock=clock+3
    quote=0
    RepairAllItems(true)
    SC.OnEvent("MERCHANT_SHOW")
    flush()
    eq(expense("REPAIRS"),repairs,"fully guild-funded auto-repair has no debit")
    BuyMerchantItem(1,1)
    change(-100)
    close()
    merchants=merchants+100
    eq(expense("MERCH"),merchants,"ordinary purchase after zero-quote guild repair")
    clock=clock+3
    quote=0
    RepairAllItems(false)
    SC.OnEvent("MERCHANT_SHOW")
    change(-95)
    BuybackItem(1)
    close()
    merchants=merchants+95
    eq(expense("MERCH"),merchants,"post-hook buyback cancels provisional unquoted repair")
    eq(expense("REPAIRS"),repairs,"ordinary spending never added to repairs")
    -- Opening fallback must expire rather than attribute a later debit.
    clock=clock+3
    quote=0
    RepairAllItems(false)
    SC.OnEvent("MERCHANT_SHOW")
    clock=clock+3
    change(-45)
    close()
    merchants=merchants+45
    eq(expense("MERCH"),merchants,"unquoted repair expectation expires")
    eq(expense("REPAIRS"),repairs,"no stale auto-repair expectation")
    eq(player.options.totalcash,money,"auto-repair reclassification preserves balance")
end
-- Auto-sell and auto-repair can produce separate wallet events or a single
-- net event. Only confirmed buyback proceeds may reconstruct a gross receipt.
do
    local function amount(mode, dir) return player.data[mode].Total[dir] end
    local repairs, revenue, merchants=amount("REPAIRS","Out"),amount("MERCH","In"),amount("MERCH","Out")
    local function open(cost)
        clock=clock+3
        buyback, saleItems={},{}
        quote=cost
        SC.OnEvent("MERCHANT_SHOW")
    end
    local function sell(slot, unit, count)
        local item={link="Junk "..slot,price=unit,count=count}
        saleItems[slot]=item
        C_Container.UseContainerItem(0,slot)
        buyback[#buyback+1]={link=item.link,price=unit*count,count=count}
        SC.OnEvent("MERCHANT_UPDATE")
    end
    local function close()
        SC.OnEvent("MERCHANT_CLOSED")
        flush()
    end
    open(1000)
    RepairAllItems(false)
    sell(1,100,3)
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    change(-700)
    close()
    repairs,revenue=repairs+1000,revenue+300
    eq(amount("REPAIRS","Out"),repairs,"net negative wallet event splits full repair")
    eq(amount("MERCH","In"),revenue,"net negative event restores confirmed junk revenue")
    eq(amount("MERCH","Out"),merchants,"net debit removed from Merchants")
    open(200)
    RepairAllItems(false)
    sell(1,150,3)
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    change(250)
    close()
    repairs,revenue=repairs+200,revenue+450
    eq(amount("REPAIRS","Out"),repairs,"net positive wallet event splits repair")
    eq(amount("MERCH","In"),revenue,"net positive event records gross revenue")
    open(250)
    RepairAllItems(false)
    sell(1,250,1)
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    change(0)
    close()
    repairs,revenue=repairs+250,revenue+250
    eq(amount("REPAIRS","Out"),repairs,"zero net wallet event retains actual repair")
    eq(amount("MERCH","In"),revenue,"zero net wallet event retains actual sale")
    -- Separate sale credit arrives after personal debit but before repair
    -- confirmation; it must not erase the repair candidate.
    open(700)
    RepairAllItems(true)
    change(-200)
    sell(1,50,2)
    change(100)
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    close()
    repairs,revenue=repairs+200,revenue+100
    eq(amount("REPAIRS","Out"),repairs,"sale credit does not discard partial repair candidate")
    eq(amount("MERCH","In"),revenue,"separate sale event counted once")
    eq(amount("MERCH","Out"),merchants,"separate debit correctly reclassified")
    -- A fully observed sale request also supports a zero-quote early repair.
    clock=clock+3
    buyback,saleItems={},{}
    quote=0
    RepairAllItems(true)
    SC.OnEvent("MERCHANT_SHOW")
    sell(1,100,2)
    change(-150)
    close()
    repairs,revenue=repairs+350,revenue+200
    eq(amount("REPAIRS","Out"),repairs,"unquoted opening repair with independently confirmed sale")
    eq(amount("MERCH","In"),revenue,"opening repair restores sale revenue")
    -- Native Sell All Junk may not expose per-slot requests. A later
    -- confirmed buyback receipt and exact quote still allow a gross split.
    open(600)
    RepairAllItems(false)
    C_MerchantFrame.SellAllJunkItems()
    change(-350)
    buyback={{link="Native junk",price=250,count=1}}
    quote=0
    SC.OnEvent("MERCHANT_UPDATE")
    SC.OnEvent("MERCHANT_UPDATE") -- repeated updates cannot duplicate sales
    close()
    repairs,revenue=repairs+600,revenue+250
    eq(amount("REPAIRS","Out"),repairs,"native bulk sale with confirmation after wallet event")
    eq(amount("MERCH","In"),revenue,"native sale receipt counted exactly once")
    -- An unconfirmed sale request is not revenue, even with a repair quote.
    open(500)
    RepairAllItems(false)
    saleItems[1]={link="Failed sale",price=100,count=1}
    C_Container.UseContainerItem(0,1)
    change(-500)
    close()
    repairs=repairs+500
    eq(amount("REPAIRS","Out"),repairs,"failed sale does not alter actual repair")
    eq(amount("MERCH","In"),revenue,"failed sale cannot create revenue")
    -- Normal buyback and merchant purchase cancel speculative split.
    open(1000)
    RepairAllItems(true)
    sell(1,100,1)
    BuyMerchantItem(1,1)
    change(-50)
    close()
    merchants=merchants+50
    eq(amount("MERCH","Out"),merchants,"purchase invalidates mixed-sale repair burst")
    eq(amount("REPAIRS","Out"),repairs,"ordinary purchase not reclassified as repair")
    eq(player.options.totalcash,money,"merchant reconciliation preserves wallet")
    buyback,saleItems={},{}
end
-- Mail receipts are classified by the collected message, not the inbox.
do
    local function income(mode) return player.data[mode].Total.In end
    local ah, mail, co, unknown = income("AH"), income("MAIL"), income("CO"), income("OTHER")
    local function collect(index, delta, autoloot)
        if autoloot then AutoLootMailItem(index) else TakeInboxMoney(index) end
        table.remove(inbox,index)
        SC.OnEvent("MAIL_INBOX_UPDATE") -- headers have already shifted
        change(delta)
    end
    inbox={
        {subject="Auction successful: Item",amount=1100,invoice="seller"},
        {subject="From a friend",amount=200,canReply=true},
        {subject="Order Canceled: Item",amount=300},
        {subject="Auction successful: prank",amount=75,canReply=true},
        {subject="Localized seller receipt",amount=400,invoice="seller"},
        {subject="Outbid on Item",amount=500},
        {subject="Order Declined: Item",amount=250},
        {subject="Auction successful: no attached money",amount=0,invoice="seller"},
    }
    SC.OnEvent("MAIL_SHOW")
    collect(2,200,false)
    eq(income("MAIL"),mail+200,"personal mail stays Mail despite AH messages")
    eq(income("AH"),ah,"uncollected auction mail cannot affect category")
    collect(1,1100,false)
    eq(income("AH"),ah+1100,"auction sale uses captured header after index shifts")
    collect(1,300,true)
    eq(income("CO"),co+300,"auto-looted crafting refund goes to Crafting Orders")
    collect(1,75,true)
    eq(income("MAIL"),mail+275,"replyable player mail with auction-like subject stays Mail")
    collect(1,400,false)
    eq(income("AH"),ah+1500,"invoice identifies seller without translated subject")
    collect(1,500,false)
    eq(income("AH"),ah+2000,"outbid refund stays auction revenue")
    collect(1,250,true)
    eq(income("CO"),co+550,"declined crafting order stays crafting revenue")
    AutoLootMailItem(1)
    change(60)
    eq(income("MAIL"),mail+335,"zero-money mail does not establish an attribution")
    SC.OnEvent("MAIL_CLOSED")
    -- Multiple collected gold amounts can appear together in one wallet event.
    SC.OnEvent("MAIL_SHOW")
    inbox={{subject="Auction successful: A",amount=700},{subject="Personal",amount=50,canReply=true},{subject="Order Declined: B",amount=150}}
    TakeInboxMoney(1); table.remove(inbox,1)
    AutoLootMailItem(1); table.remove(inbox,1)
    TakeInboxMoney(1); table.remove(inbox,1)
    SC.OnEvent("MAIL_INBOX_UPDATE")
    change(900)
    eq(income("AH"),ah+2700,"coalesced wallet change keeps auction portion")
    eq(income("MAIL"),mail+385,"coalesced wallet change keeps personal portion")
    eq(income("CO"),co+700,"coalesced wallet change keeps crafting portion")
    change(0)
    eq(income("AH"),ah+2700,"duplicate money event does not replay mail")
    -- Mail closed before the actual wallet event.
    inbox={{subject="Auction successful: Late",amount=125}}
    TakeInboxMoney(1)
    SC.OnEvent("MAIL_CLOSED")
    change(125)
    eq(income("AH"),ah+2825,"late collection survives mailbox close")
    -- Failure, expiry and mismatches never apply stale AH context.
    SC.OnEvent("MAIL_SHOW")
    inbox={{subject="Auction successful: Failed",amount=90}}
    TakeInboxMoney(1)
    SC.OnEvent("MAIL_FAILED")
    change(90)
    eq(income("MAIL"),mail+475,"failed collection cannot classify later same amount")
    TakeInboxMoney(1)
    clock=clock+6
    change(90)
    eq(income("MAIL"),mail+565,"expired request cannot classify later same amount")
    TakeInboxMoney(1)
    change(20)
    change(90)
    eq(income("MAIL"),mail+675,"mismatched positive wallet change discards ambiguous request")
    TakeInboxMoney(1)
    SC.OnEvent("MAIL_CLOSED")
    clock=clock+3
    change(90)
    eq(income("OTHER"),unknown+90,"closed request expires without affecting later income")
    eq(income("AH"),ah+2825,"no stale auction classification")
    SC.OnEvent("MAIL_SHOW")
    local beforeOut = player.data.MAIL.Total.Out
    change(-30)
    eq(player.data.MAIL.Total.Out,beforeOut+30,"mail postage remains Mail expenditure")
    SC.OnEvent("MAIL_CLOSED")
    eq(player.options.totalcash,money,"mail classification preserves actual wallet balance")
    flush()
end
-- Runtime GlobalStrings support localized prefixes, suffixes, formatting,
-- and literal pattern characters without maintaining AceLocale copies.
do
    SC.OnEvent("MAIL_SHOW")
    local function verify(subject, mode, invoice, canReply)
        local modes={"AH","CO","MAIL"}
        local before={}
        for _,category in ipairs(modes) do before[category]=player.data[category].Total.In end
        inbox={{subject=subject,amount=42,invoice=invoice,canReply=canReply}}
        TakeInboxMoney(1)
        inbox={}
        change(42)
        for _,category in ipairs(modes) do
            eq(player.data[category].Total.In,before[category]+(category==mode and 42 or 0),
                tostring(subject).." / "..category)
        end
    end
    verify("Auction expired: Sword","AH")
    verify("Auction canceled: Sword","AH")
    verify("Auction won: Sword","AH")
    verify("Sale Pending: Sword","AH")
    verify("Order Expired: Sword","CO")
    verify("Order Filled: Sword","CO")
    verify("Order Sent: Sword","CO")
    -- A subject with an item-first localized format must match in full.
    AUCTION_OUTBID_MAIL_SUBJECT="竞标%s失败"
    verify("竞标长剑失败","AH")
    verify("竞标长剑","MAIL")
    verify("竞标长剑失败额外","MAIL")
    verify("Outbid on Sword","MAIL") -- no hard-coded English fallback
    CONSORTIUM_CANCEL_MAIL_SUBJECT_FMT="%1$s – commande annulée (100%%)."
    verify("Épée – commande annulée (100%).","CO")
    verify("Épée – commande annulée (100%)x","MAIL")
    verify("Épée – commande annulée (100%).","MAIL",nil,true)
    -- Invoice classification remains first priority even if a subject looks
    -- like a crafting order. Unrecognized or unavailable formats are safe.
    verify("Épée – commande annulée (100%).","AH","seller")
    AUCTION_EXPIRED_MAIL_SUBJECT=nil
    verify("Auction expired: Sword","MAIL")
    AUCTION_REMOVED_MAIL_SUBJECT="%s"
    verify("Unrecognized system mail","MAIL")
    AUCTION_WON_MAIL_SUBJECT="%q"
    verify("Auction won: Sword","MAIL")
    verify(nil,"MAIL")
    SC.OnEvent("MAIL_CLOSED")
    flush()
end
-- Auto-loot, group loot and wallet/chat ordering: receipts are evidence,
-- not additional income, and only the player's share may be counted.
do
    local player=Accountant_SaveData[SC.player]
    local function income(mode) return player.data[mode].Session.In end
    local slots=1
    GetNumLootItems=function() return slots end
    GetLootSlotType=function() return 2 end
    YOU_LOOT_MONEY="You loot %s"
    LOOT_MONEY_SPLIT="Your share of the loot is %s."
    YOU_LOOT_MONEY_GUILD="You loot %s (%s deposited to guild bank)"
    LOOT_MONEY_SPLIT_GUILD="Your share of the loot is %s. (%s deposited to guild bank)"
    local units={"Gold","Silver","Copper"}
    GetCoinText=function(amount,separator)
        local values={math.floor(amount/10000),math.floor(amount/100)%100,amount%100}
        local parts={}
        for i,n in ipairs(values) do if n>0 then parts[#parts+1]=n.." "..units[i] end end
        return table.concat(parts,separator or ", ")
    end
    SC.OnEvent("LOOT_CLOSED")
    local loot,unknown=income("LOOT"),income("OTHER")
    SC.OnEvent("LOOT_READY",true)
    change(12345)
    SC.OnEvent("LOOT_OPENED",true)
    SC.OnEvent("LOOT_CLOSED")
    SC.OnEvent("CHAT_MSG_MONEY","You loot 1 Gold, 23 Silver, 45 Copper")
    eq(income("LOOT"),loot+12345,"loot-ready event before auto-loot wallet update")
    eq(income("OTHER"),unknown,"auto-loot avoids Unknown")
    loot=income("LOOT")
    SC.OnEvent("LOOT_READY",true)
    SC.OnEvent("LOOT_CLOSED")
    change(456)
    eq(income("LOOT"),loot+456,"coin-bearing loot window closes before wallet")
    SC.OnEvent("CHAT_MSG_MONEY","You loot 4 Silver, 56 Copper")
    loot=income("LOOT")
    -- Chat confirmation comes first, without any loot window.
    SC.OnEvent("CHAT_MSG_MONEY","Your share of the loot is 2 Silver.")
    eq(income("LOOT"),loot,"chat alone cannot create gold")
    change(200)
    eq(income("LOOT"),loot+200,"group receipt before wallet")
    loot=income("LOOT")
    -- Wallet update arrives before the localized chat confirmation.
    change(321)
    eq(income("OTHER"),unknown+321,"unclassified wallet increase recorded once")
    SC.OnEvent("CHAT_MSG_MONEY","You loot 3 Silver, 21 Copper (5 Gold deposited to guild bank)")
    eq(income("OTHER"),unknown,"late guild loot receipt moves exact Unknown income")
    eq(income("LOOT"),loot+321,"only personal loot counted")
    loot=income("LOOT")
    -- Several chat messages may describe a single coalesced wallet event.
    SC.OnEvent("CHAT_MSG_MONEY","You loot 11 Copper")
    SC.OnEvent("CHAT_MSG_MONEY","You loot 22 Copper")
    change(33)
    eq(income("LOOT"),loot+33,"coalesced wallet credit, chat first")
    loot=income("LOOT")
    change(55)
    SC.OnEvent("CHAT_MSG_MONEY","You loot 25 Copper")
    SC.OnEvent("CHAT_MSG_MONEY","You loot 30 Copper")
    eq(income("LOOT"),loot+55,"coalesced wallet credit, chat last")
    eq(income("OTHER"),unknown,"coalesced receipt does not double count")
    loot=income("LOOT")
    -- Use a positional template and fully localized denomination labels.
    YOU_LOOT_MONEY_GUILD="%2$s wurden eingezahlt; erhalten: %1$s."
    units={"Gold","Silber","Kupfer"}
    SC.OnEvent("CHAT_MSG_MONEY","7 Gold wurden eingezahlt; erhalten: 1 Silber, 9 Kupfer.")
    change(109)
    eq(income("LOOT"),loot+109,"localized positional guild receipt identifies personal share")
    loot=income("LOOT")
    -- Another player's message is not the player's loot.
    SC.OnEvent("CHAT_MSG_MONEY","Someone else loots 90 Kupfer")
    change(90)
    eq(income("OTHER"),unknown+90,"other player's loot is ignored")
    eq(income("LOOT"),loot,"other player's receipt cannot classify wallet")
    unknown=income("OTHER")
    -- An item-only window and an expired receipt do not make unrelated
    -- gold look like loot; a protected chat payload is ignored.
    slots=0
    SC.OnEvent("LOOT_READY",true)
    SC.OnEvent("LOOT_CLOSED")
    change(13)
    eq(income("OTHER"),unknown+13,"item-only loot does not leave stale category")
    unknown=income("OTHER")
    YOU_LOOT_MONEY="Erhalten: %s."
    SC.OnEvent("CHAT_MSG_MONEY","Erhalten: 14 Kupfer.")
    clock=clock+3
    change(14)
    eq(income("OTHER"),unknown+14,"expired loot receipt cannot classify later income")
    unknown=income("OTHER")
    issecretvalue=function(value) return value=="protected" end
    SC.OnEvent("CHAT_MSG_MONEY","protected")
    issecretvalue=nil
    eq(income("OTHER"),unknown,"protected chat payload safely ignored")
    eq(income("LOOT"),loot,"no extra loot created")
    assert(AccountantFrame.events.LOOT_READY and AccountantFrame.events.CHAT_MSG_MONEY,"loot evidence events registered")
    flush()
end

-- Every locale loaded by the manifest provides all English master keys.
-- Existing explicit English fallbacks remain supported; formatting tokens
-- must be consistent so translated confirmations cannot break formatting.
do
    local manifestFile=assert(io.open("Locale/Locales.xml","r"))
    local manifest=manifestFile:read("*a")
    manifestFile:close()
    local originalLibStub=LibStub
    local seen={}
    local locales={}
    local keys={
        "Support",
        "Support instructions",
        "GitHub issues URL",
    }
    for file in manifest:gmatch('<Script file="([^"]+)"') do
        local registered, localeTable=nil, {}
        LibStub=function(name)
            eq(name,"AceLocale-3.0","locale library")
            return {NewLocale=function(_, addon, locale)
                eq(addon,"Accountant","locale addon")
                registered=locale
                return localeTable
            end}
        end
        dofile("Locale/"..file)
        assert(registered,"locale registers: "..file)
        assert(localeTable["Total Gold"] == true or type(localeTable["Total Gold"]) == "string", "normalized total gold key: "..file)
        assert(localeTable["Total Gold "] == nil, "no legacy trailing-space total gold key: "..file)
        for _,obsolete in ipairs({"Auction successful:","Outbid","Order Declined:","Order Canceled:"}) do
            assert(localeTable[obsolete] == nil,"mail key supplied by Blizzard: "..file.." / "..obsolete)
        end
        assert(not seen[registered],"locale registered once: "..registered)
        seen[registered]=true
        locales[registered]=localeTable
        for _,key in ipairs(keys) do
            local value=localeTable[key]
            if registered=="enUS" then
                assert(value==true or type(value)=="string","English support key: "..key)
            else
                assert(type(value)=="string" and value~="" and value~=key,"translated support key: "..registered.." / "..key)
            end
        end
    end
    LibStub=originalLibStub
    for _,locale in ipairs({"enUS","deDE","esES","esMX","frFR","itIT","koKR","ptBR","ruRU","zhCN","zhTW"}) do
        assert(seen[locale],"locale manifest includes "..locale)
    end
    local function placeholders(value)
        local tokens={}
        for token in value:gmatch("%%[sdif]") do tokens[#tokens+1]=token end
        table.sort(tokens)
        return table.concat(tokens)
    end
    for locale, entries in pairs(locales) do
        for key in pairs(entries) do
            assert(locales.enUS[key] ~= nil, "obsolete locale key: "..locale.." / "..key)
        end
        for key, english in pairs(locales.enUS) do
            local value=entries[key]
            assert(value==true or (type(value)=="string" and value~=""),
                "missing or empty locale key: "..locale.." / "..key)
            local source=english==true and key or english
            local translation=value==true and key or value
            eq(placeholders(translation),placeholders(source),"format placeholders: "..locale.." / "..key)
        end
    end
end
print("PASS: legacy date migration and period backups, connected/all realms, pagination, transactions, calendar rollovers, guild repair fallback, early auto-repair, mixed merchant sales and event ordering, delayed Warband transfers, auto-loot and localized loot receipts, per-message mail and localized GlobalStrings, broker, export, keybind, options and locale completeness")
