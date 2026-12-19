-- Merges a newer csv file of the taxi data into ours, on made up data.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local update = dofile(ROOT .. "scripts/src/csvupdate.lua")(ROOT .. "scripts")

local ours = 'Name_lang,Pos_0,ID\r\n"Northshire Abbey",-8888.98046875,1\r\n"Stormwind",-0.54000002146,2\r\n'

-- the same values written to fewer digits, with the archive's column names
do
  local text, stats = update.merge(ours, "Name_lang,Pos[0],ID\nNorthshire Abbey,-8888.98,1\nStormwind,-0.54,2\n")
  check(text == ours, "the same values leave the file as it is, line endings too")
  check(type(stats) == "table" and stats.same == 2 and stats.added + stats.changed + stats.removed == 0, "both rows are the same")
end

-- a new row, a moved one and a gone one
do
  local text, stats = update.merge(ours, 'Name_lang,Pos[0],ID\nNorthshire Abbey,-8890.5,1\n"Goldshire, Elwynn",12.25,3\n')
  check(text == 'Name_lang,Pos_0,ID\r\nNorthshire Abbey,-8890.5,1\r\n"Goldshire, Elwynn",12.25,3\r\n', "a changed and a new row are written as the archive has them")
  check(type(stats) == "table" and stats.changed == 1 and stats.added == 1 and stats.removed == 1, "one changed, one new and one gone")
end

-- other columns are not merged
do
  local text, why = update.merge(ours, "Name_lang,Pos[1],ID\nNorthshire Abbey,1,1\n")
  check(text == nil and why == "the columns are not the same", "files with other columns are left alone")
end

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
