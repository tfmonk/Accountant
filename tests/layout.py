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
dropdown_button = main.find("./ui:Frames/ui:DropdownButton[@name='Accountant_CharDropDown']", NS)
assert dropdown_button.attrib["inherits"] == "WowStyle1DropdownTemplate", "retail native scrolling menu"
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

# Period dates have a dedicated two-line slot between the ledger and tabs.
# Their text is empty on All Chars, which uses the same slot for pagination.
period_label = main.find(".//ui:FontString[@name='$parentExtra']", NS)
period_value = main.find(".//ui:FontString[@name='$parentExtraValue']", NS)
period_anchor = period_label.find("./ui:Anchors/ui:Anchor", NS)
value_anchor = period_value.find("./ui:Anchors/ui:Anchor", NS)
assert period_anchor.attrib["point"] == "TOP" and period_anchor.attrib["relativePoint"] == "BOTTOM"
assert period_anchor.attrib["relativeTo"] == "$parent" and int(period_anchor.attrib["x"]) == 0
assert value_anchor.attrib["point"] == "TOP" and value_anchor.attrib["relativePoint"] == "BOTTOM"
assert value_anchor.attrib["relativeTo"] == "$parentExtra" and int(value_anchor.attrib["x"]) == 0
label_size = period_label.find("./ui:Size", NS)
value_size = period_value.find("./ui:Size", NS)
period_top = height - int(period_anchor.attrib["y"])
period_bottom = period_top + int(label_size.attrib["y"]) - int(value_anchor.attrib["y"]) + int(value_size.attrib["y"])
assert period_top >= last_row_bottom + 4, "period label must not cover ledger"
assert period_bottom <= tabs_top - 4, "period date must not cover tabs"
assert all(0 < int(size.attrib["x"]) <= width for size in (label_size, value_size)), "period text fits inside frame"
assert int(value_anchor.attrib["y"]) <= -1, "period date must not overlap its label"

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
print("PASS: seven independent tabs, correct visible order, all inside frame, rows and title separated, page controls and period dates above tabs, settings cog beside close button")
