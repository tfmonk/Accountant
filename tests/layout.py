"""Static checks for the Accountant frame; run from the repository root."""
from pathlib import Path
import xml.etree.ElementTree as ET

NS = {"ui": "http://www.blizzard.com/wow/ui/"}
root = ET.parse(Path(__file__).resolve().parents[1] / "Accountant.xml")
main = root.find("./ui:Frame[@name='AccountantFrame']", NS)
frame_size = main.find("./ui:Size/ui:AbsDimension", NS)
width, height = int(frame_size.attrib["x"]), int(frame_size.attrib["y"])
template = root.find("./ui:Button[@name='AccountantTabTemplate']", NS)
tab_size = template.find("./ui:Size", NS)
tab_width, tab_height = int(tab_size.attrib["x"]), int(tab_size.attrib["y"])
assert template.attrib["inherits"] == "BackdropTemplate"

tabs = main.findall("./ui:Frames/ui:Button[@inherits='AccountantTabTemplate']", NS)
assert [int(tab.attrib["id"]) for tab in tabs] == [1, 2, 3, 6, 7, 4, 5], "visible order and legacy IDs"
positions = []
for tab in tabs:
    anchor = tab.find("./ui:Anchors/ui:Anchor", NS)
    assert anchor.attrib["point"] == anchor.attrib["relativePoint"] == "BOTTOMLEFT"
    assert "relativeTo" not in anchor.attrib, "tabs must not chain to each other's width"
    x, y = int(anchor.attrib["x"]), int(anchor.attrib["y"])
    assert 0 <= x and x + tab_width <= width and 0 <= y and y + tab_height <= height
    positions.append((x, y))
assert len({y for _, y in positions}) == 1
assert all(b[0] - a[0] >= tab_width for a, b in zip(positions, positions[1:]))

# Keep the last ledger row above the tab bar, and the dropdown below the title.
row = main.find("./ui:Frames/ui:Frame[@name='$parentRow1']/ui:Anchors/ui:Anchor/ui:Offset/ui:AbsDimension", NS)
row_size = root.find("./ui:Frame[@name='AccountantRowTemplate']/ui:Size/ui:AbsDimension", NS)
last_row_bottom = -int(row.attrib["y"]) + 14 * (int(row_size.attrib["y"]) + 1) + int(row_size.attrib["y"])
tabs_top = height - (positions[0][1] + tab_height)
assert last_row_bottom < tabs_top, "ledger must not overlap tab bar"
# The grid follows column edges rather than fixed X coordinates, so resizing
# the headers and row cells for All Chars moves both dividers together.
row_template = root.find("./ui:Frame[@name='AccountantRowTemplate']", NS)
rows = main.findall("./ui:Frames/ui:Frame[@inherits='AccountantRowTemplate']", NS)
assert len(rows) == 15
for index, cell in enumerate(rows[1:], 1):
    anchor = cell.find("./ui:Anchors/ui:Anchor", NS)
    assert anchor.attrib["relativeTo"] == f"$parentRow{index}"
    assert anchor.find("./ui:Offset/ui:AbsDimension", NS).attrib == {"x": "0", "y": "-1"}
def grid_texture(parent, name, dimension):
    texture = parent.find(f"./ui:Layers/ui:Layer/ui:Texture[@parentKey='{name}']", NS)
    assert texture is not None, f"missing grid rule {name}"
    assert texture.find("./ui:Size", NS).attrib[dimension] == "1"
    color = texture.find("./ui:Color", NS)
    assert 0 < float(color.attrib["a"]) <= 0.2, "grid must be subtle"
    assert all(float(color.attrib[k]) == 1 for k in "rgb")
    return [anchor.attrib for anchor in texture.findall("./ui:Anchors/ui:Anchor", NS)]

assert grid_texture(row_template, "RowDivider", "y") == [
    {"point": "LEFT", "relativePoint": "TOPLEFT", "x": "1", "y": "0"},
    {"point": "RIGHT", "relativePoint": "TOPRIGHT", "x": "9", "y": "0"},
]
for name, column, header in [
    ("Source", "$parentTitle", "$parentSource"),
    ("Revenue", "$parentIn", "$parentIn"),
]:
    assert grid_texture(row_template, name + "Divider", "x") == [
        {"point": "TOP", "relativeTo": column, "relativePoint": "TOPRIGHT", "x": "0", "y": "3"},
        {"point": "BOTTOM", "relativeTo": column, "relativePoint": "BOTTOMRIGHT", "x": "0", "y": "-3"},
    ]
    assert grid_texture(main, name + "HeaderDivider", "x") == [
        {"point": "TOP", "relativeTo": header, "relativePoint": "TOPRIGHT", "x": "0", "y": "2"},
        {"point": "BOTTOM", "relativeTo": header, "relativePoint": "BOTTOMRIGHT", "x": "0", "y": "0"},
    ]
# Outer border joins all internal rules, including the last row and header.
left = int(row.attrib["x"]) + 1
right = int(row.attrib["x"]) + int(row_size.attrib["x"]) + 9
header = main.find("./ui:Layers/ui:Layer/ui:FontString[@name='$parentSource']", NS)
header_offset = header.find("./ui:Anchors/ui:Anchor/ui:Offset/ui:AbsDimension", NS)
top = int(header_offset.attrib["y"]) + 2
bottom = -(last_row_bottom + 1)
for name, y in [("TableTopEdge", top), ("TableBottomEdge", bottom)]:
    assert grid_texture(main, name, "y") == [
        {"point": "LEFT", "relativePoint": "TOPLEFT", "x": str(left), "y": str(y)},
        {"point": "RIGHT", "relativePoint": "TOPLEFT", "x": str(right), "y": str(y)},
    ]
for name, x in [("TableLeftEdge", left), ("TableRightEdge", right)]:
    assert grid_texture(main, name, "x") == [
        {"point": "TOP", "relativePoint": "TOPLEFT", "x": str(x), "y": str(top)},
        {"point": "BOTTOM", "relativePoint": "TOPLEFT", "x": str(x), "y": str(bottom)},
    ]
assert 0 < left < right < width, "outer grid fits frame"
assert int(header_offset.attrib["x"]) - left == 4, "left edge has padding"
assert right - (int(header_offset.attrib["x"]) + int(row_size.attrib["x"])) == 4, "right edge has padding"
text_offset = row_template.find("./ui:Layers/ui:Layer/ui:FontString[@name='$parentTitle']/ui:Anchors/ui:Anchor/ui:Offset/ui:AbsDimension", NS)
text_size = row_template.find("./ui:Layers/ui:Layer/ui:FontString[@name='$parentTitle']/ui:Size/ui:AbsDimension", NS)
assert int(row_size.attrib["y"]) + 1 == int(text_size.attrib["y"]) + 6, "vertical rules span the row and gap"
assert -int(text_offset.attrib["y"]) + int(text_size.attrib["y"]) / 2 == (int(row_size.attrib["y"]) + 1) / 2, "text centered vertically in row"
assert -bottom < tabs_top, "grid ends above tabs"

# Explicit Cache Box inputs have independent suffix regions and consistent
# gaps (including Update), not the inherited money frame's reported width.
cache_template = root.find("./ui:EditBox[@name='AccountantCacheInputTemplate']", NS)
assert cache_template.attrib["inherits"] == "InputBoxTemplate"
assert cache_template.attrib["numeric"] == "true" and cache_template.attrib["autoFocus"] == "false"
suffix = cache_template.find("./ui:Layers/ui:Layer/ui:FontString[@parentKey='Denomination']", NS)
assert suffix.find("./ui:Size", NS).attrib == {"x": "12", "y": "14"}
assert suffix.find("./ui:Anchors/ui:Anchor", NS).attrib == {"point": "RIGHT", "x": "-4", "y": "0"}
assert "SetTextInsets(4, 20, 0, 0)" in cache_template.find("./ui:Scripts/ui:OnLoad", NS).text
cache = main.find("./ui:Frames/ui:Frame[@name='$parentCacheAmount']", NS)
assert "inherits" not in cache.attrib
cache_size = cache.find("./ui:Size", NS)
fields = cache.findall("./ui:Frames/ui:EditBox", NS)
assert [field.attrib["name"] for field in fields] == ["$parentGold", "$parentSilver", "$parentCopper"]
assert all(field.attrib["inherits"] == "AccountantCacheInputTemplate" for field in fields)
assert [field.attrib["letters"] for field in fields] == ["12", "2", "2"]
for field, prev in zip(fields[1:],fields):
    assert field.find("./ui:Anchors/ui:Anchor", NS).attrib == {
        "point": "LEFT", "relativeTo": prev.attrib["name"], "relativePoint": "RIGHT", "x": "12", "y": "0"
    }
assert sum(int(field.find("./ui:Size", NS).attrib["x"]) for field in fields) + 24 == int(cache_size.attrib["x"])
update = main.find("./ui:Frames/ui:Button[@name='$parentCacheUpdate']", NS)
assert update.find("./ui:Anchors/ui:Anchor", NS).attrib == {
    "point": "LEFT", "relativeTo": "$parentCacheAmountCopper", "relativePoint": "RIGHT", "x": "12", "y": "0"
}
assert all(int(field.find("./ui:Size", NS).attrib["y"]) == int(cache_size.attrib["y"]) for field in fields)
button_size = update.find("./ui:Size/ui:AbsDimension", NS)
assert int(button_size.attrib["y"]) == int(cache_size.attrib["y"])
cache_label = main.find("./ui:Layers/ui:Layer/ui:FontString[@name='$parentCacheBox']", NS)
label_offset = cache_label.find("./ui:Anchors/ui:Anchor/ui:Offset/ui:AbsDimension", NS)
cache_offset = cache.find("./ui:Anchors/ui:Anchor", NS)
assert int(label_offset.attrib["x"]) + int(cache_offset.attrib["x"]) + int(cache_size.attrib["x"]) + 12 + int(button_size.attrib["x"]) < width
assert int(label_offset.attrib["y"]) - int(cache_size.attrib["y"]) > 0

# Pagination is visible on All Chars only, in a centered row between the
# bottom of the ledger and the top of the tabs.
page_controls = [
    main.find("./ui:Frames/ui:Button[@name='$parentCharacterPrevious']", NS),
    main.find("./ui:Frames/ui:Button[@name='$parentCharacterNext']", NS),
]
page_label = main.find(".//ui:FontString[@name='$parentCharacterPage']", NS)
assert all(control.attrib["hidden"] == "true" for control in [*page_controls, page_label])
page_positions = []
for control in page_controls:
    anchor = control.find("./ui:Anchors/ui:Anchor", NS)
    assert anchor.attrib["point"] == "BOTTOM"
    x, y = int(anchor.attrib["x"]), int(anchor.attrib["y"])
    control_height = int(control.find("./ui:Size", NS).attrib["y"])
    assert y >= positions[0][1] + tab_height + 4, "pagination must be above tabs"
    assert height - (y + control_height) >= last_row_bottom + 4, "pagination must not cover ledger"
    page_positions.append((x, y, control_height))
assert page_positions[0][0] < 0 < page_positions[1][0]
assert page_positions[0][0] == -page_positions[1][0], "arrows centered"
assert page_positions[0][1:] == page_positions[1][1:], "arrows aligned"
label_anchor = page_label.find("./ui:Anchors/ui:Anchor", NS)
assert int(label_anchor.attrib["x"]) == 0
assert page_positions[0][1] < int(label_anchor.attrib["y"]) < page_positions[0][1] + page_positions[0][2]

title = main.find(".//ui:FontString[@name='$parentTitleText']/ui:Anchors/ui:Anchor/ui:Offset/ui:AbsDimension", NS)
dropdown_button = main.find("./ui:Frames/ui:Button[@name='Accountant_CharDropDown']", NS)
assert dropdown_button.attrib["inherits"] == "BackdropTemplate", "independent character selector"
assert dropdown_button.find("./ui:Scripts/ui:OnClick", NS).text.strip() == "Accountant.CharDropDown_Toggle();"
dropdown = dropdown_button.find("./ui:Anchors/ui:Anchor/ui:Offset/ui:AbsDimension", NS)
assert -int(dropdown.attrib["y"]) >= -int(title.attrib["y"]) + 14
search = main.find("./ui:Frames/ui:EditBox[@name='Accountant_CharSearch']", NS)
assert search.attrib["inherits"] == "SearchBoxTemplate" and search.attrib["autoFocus"] == "false"
search_anchor = search.find("./ui:Anchors/ui:Anchor", NS)
assert search_anchor.attrib["relativeTo"] == "Accountant_CharDropDown"
assert search_anchor.attrib["point"] == "LEFT" and search_anchor.attrib["relativePoint"] == "RIGHT"
search_width = int(search.find("./ui:Size", NS).attrib["x"])
dropdown_width = int(dropdown_button.find("./ui:Size/ui:AbsDimension", NS).attrib["x"])
assert int(dropdown.attrib["x"]) + dropdown_width + int(search_anchor.attrib["x"]) + search_width <= width, "search and dropdown fit inside frame"
assert "Accountant.CharacterSearch_OnTextChanged" in search.find("./ui:Scripts/ui:OnTextChanged", NS).text

# Period dates are a single row above Revenue, aligned with the summary.
# They must stay below the dropdown/search controls and left of the filters.
period_label = main.find(".//ui:FontString[@name='$parentExtra']", NS)
period_value = main.find(".//ui:FontString[@name='$parentExtraValue']", NS)
period_anchor = period_label.find("./ui:Anchors/ui:Anchor", NS)
value_anchor = period_value.find("./ui:Anchors/ui:Anchor", NS)
assert period_anchor.attrib["point"] == "BOTTOMLEFT" and period_anchor.attrib["relativePoint"] == "TOPLEFT"
assert period_anchor.attrib["relativeTo"] == "$parentTotalIn" and int(period_anchor.attrib["x"]) == 0
assert value_anchor.attrib["point"] == value_anchor.attrib["relativePoint"] == "TOPRIGHT"
assert value_anchor.attrib["relativeTo"] == "$parentTotalInValue" and int(value_anchor.attrib["x"]) == 0
label_size = period_label.find("./ui:Size", NS)
value_size = period_value.find("./ui:Size", NS)
revenue = main.find(".//ui:FontString[@name='$parentTotalIn']/ui:Anchors/ui:Anchor/ui:Offset/ui:AbsDimension", NS)
revenue_top = -int(revenue.attrib["y"])
dropdown_height = int(dropdown_button.find("./ui:Size/ui:AbsDimension", NS).attrib["y"])
dropdown_bottom = -int(dropdown.attrib["y"]) + dropdown_height
search_height = int(search.find("./ui:Size", NS).attrib["y"])
search_bottom = -int(dropdown.attrib["y"]) + (dropdown_height + search_height) / 2 - int(search_anchor.attrib["y"])
period_bottom = revenue_top - int(period_anchor.attrib["y"])
period_top = period_bottom - int(label_size.attrib["y"])
assert period_top >= max(dropdown_bottom, search_bottom) + 4, "period text must not overlap selectors"
assert period_bottom <= revenue_top - 3, "period text must not overlap Revenue"
assert int(label_size.attrib["y"]) == int(value_size.attrib["y"]), "period label and date share one line"
assert int(value_anchor.attrib["y"]) == int(period_anchor.attrib["y"]) + int(label_size.attrib["y"])
summary_label = root.find("./ui:FontString[@name='AccountantTextTemplate']/ui:Size/ui:AbsDimension", NS)
summary_value = root.find("./ui:FontString[@name='AccountantValueTemplate']/ui:Size/ui:AbsDimension", NS)
assert int(label_size.attrib["x"]) == int(summary_label.attrib["x"])
assert int(value_size.attrib["x"]) == int(summary_value.attrib["x"]), "period date aligns with revenue value"
filter_offset = main.find("./ui:Frames/ui:CheckButton[@name='AccountantFrameAllianceToggleButton']/ui:Anchors/ui:Anchor/ui:Offset/ui:AbsDimension", NS)
period_right = int(revenue.attrib["x"]) + int(label_size.attrib["x"]) + int(value_size.attrib["x"])
assert period_right + 32 <= width + int(filter_offset.attrib["x"]), "leave room for faction filter checkboxes"

# Every summary row has the same fixed left and right alignment origins.
# Avoid repeated centering/relative-width anchors that could accumulate drift.
revenue_value = main.find(".//ui:FontString[@name='$parentTotalInValue']/ui:Anchors/ui:Anchor", NS)
assert revenue_value.attrib == {"point": "TOPLEFT", "relativeTo": "$parentTotalIn", "relativePoint": "TOPRIGHT", "x": "0", "y": "0"}
for n, name in enumerate(("TotalOut", "TotalFlow", "TotalWarband", "MoneyTotal"), 1):
    label = main.find(f".//ui:FontString[@name='$parent{name}']", NS)
    value = main.find(f".//ui:FontString[@name='$parent{name}Value']", NS)
    assert label.attrib["inherits"] == "AccountantTextTemplate" and label.attrib["justifyH"] == "LEFT"
    assert value.attrib["inherits"] == "AccountantValueTemplate" and value.attrib["justifyH"] == "RIGHT"
    assert label.find("./ui:Anchors/ui:Anchor", NS).attrib == {"point": "TOPLEFT", "relativeTo": "$parentTotalIn", "relativePoint": "TOPLEFT", "x": "0", "y": str(-13*n)}
    assert value.find("./ui:Anchors/ui:Anchor", NS).attrib == {"point": "TOPRIGHT", "relativeTo": "$parentTotalInValue", "relativePoint": "TOPRIGHT", "x": "0", "y": str(-13*n)}

# The gear belongs in the header, immediately left of the close button.
cog = main.find("./ui:Frames/ui:Button[@name='$parentSettingsButton']", NS)
cog_anchor = cog.find("./ui:Anchors/ui:Anchor", NS)
assert cog_anchor.attrib == {"point": "RIGHT", "relativeTo": "$parentCloseButton", "relativePoint": "LEFT", "x": "-1", "y": "0"}
for state in ["NormalTexture", "HighlightTexture"]:
    texture = cog.find(f"./ui:{state}", NS)
    assert texture.attrib["file"] == r"Interface\WorldMap\Gear_64"
    coords = texture.find("./ui:TexCoords", NS)
    assert coords.attrib == {"left": "0", "right": "0.5", "top": "0", "bottom": "0.5"}, "show one cog, not the full sprite sheet"
assert "Accountant.OpenSettings()" in cog.find("./ui:Scripts/ui:OnClick", NS).text
assert "Accountant.SettingsButton_OnEnter(self)" in cog.find("./ui:Scripts/ui:OnEnter", NS).text
print("PASS: seven independent tabs, correct visible order, all inside frame, period dates above Revenue, page controls above tabs, settings cog beside close button, faint grid aligned to columns and rows, Cache Box inputs and button spaced consistently")
