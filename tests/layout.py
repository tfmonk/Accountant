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
title = main.find(".//ui:FontString[@name='$parentTitleText']/ui:Anchors/ui:Anchor/ui:Offset/ui:AbsDimension", NS)
dropdown = main.find("./ui:Frames/ui:Frame[@name='Accountant_CharDropDown']/ui:Anchors/ui:Anchor/ui:Offset/ui:AbsDimension", NS)
assert -int(dropdown.attrib["y"]) >= -int(title.attrib["y"]) + 14
print("PASS: seven independent tabs, correct visible order, all inside frame, rows and title separated")
