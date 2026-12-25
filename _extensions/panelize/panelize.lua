--- Give the cells of a marked block a second side. `.to-webr` and `.to-pyodide`
--- show the results, with a button that turns them into cells that readers can
--- run, or with tabs. `.to-source` has tabs for the results and the source.

---@alias Language "r"|"python"

--- The class that quarto-webr or quarto-pyodide looks for on a cell
---@type table<Language, string>
local interactive_classes = { r = "{webr-r}", python = "{pyodide-python}" }

--- The settings under `panelize` in the document. A block can have its own.
local settings = {
  ---@type string|nil How readers get to the cells they can run: `button` or `tabs`
  switch_with = nil,
  ---@type string[]|nil Tabs of the blocks for webR and Pyodide, in order
  tabs = nil,
  ---@type string|nil Blocks in one group switch tabs together
  group = nil,
  ---@type table<string, string>
  titles = { result = "Result", interactive = "Interactive", source = "Source" },
  --- What the button says before and after a reader presses it
  ---@type table<string, string>
  button = { try = "Try it", back = "Back to the original" }
}

---@param message string
local function warn(message)
  quarto.log.warning("[panelize] " .. message)
end

--- Read the names of tabs, and leave out those that don't exist.
---@param value any A list, or text such as "interactive, result"
---@return string[]
local function read_tabs(value)
  local text = pandoc.utils.type(value) == "List"
    and table.concat(pandoc.List(value):map(pandoc.utils.stringify), " ")
    or pandoc.utils.stringify(value)
  local names = pandoc.List()
  for name in text:gmatch("[^%s,]+") do
    if settings.titles[name] then
      names:insert(name)
    else
      warn("There is no tab `" .. name .. "`. Use `result`, `interactive` or `source`.")
    end
  end
  return names
end

---@param value any
---@return string|nil
local function read_switch(value)
  local name = pandoc.utils.stringify(value)
  if name == "button" or name == "tabs" then return name end
  warn("Readers can't switch with `" .. name .. "`. Use `button` or `tabs`.")
end

---@param meta pandoc.Meta
local function read_settings(meta)
  local options = meta.panelize
  if pandoc.utils.type(options) ~= "table" then return end
  if options["switch-with"] then settings.switch_with = read_switch(options["switch-with"]) end
  if options.tabs then settings.tabs = read_tabs(options.tabs) end
  if options.group then settings.group = pandoc.utils.stringify(options.group) end
  for name, title in pairs(options.titles or {}) do
    for _, texts in ipairs({ settings.titles, settings.button }) do
      if texts[name] then texts[name] = pandoc.utils.stringify(title) end
    end
  end
end

---@class Code
---@field language Language|nil Nil for languages that can't become interactive
---@field options string The `#|` lines, each with its line break. Only cells with `echo: fenced` have them.
---@field code string

--- Split the code of a cell into its options and the code itself.
---@param block pandoc.CodeBlock
---@return Code
local function read_code(block)
  local name, text = block.text:match("^```+{+(%a+)[^\n]*\n(.-)\n?```+%s*$")
  text = text or block.text
  name = name or block.classes[1]

  local options = ""
  while name and text:match("^#|") do
    local line, rest = text:match("^([^\n]*\n?)(.*)$")
    options, text = options .. line, rest
  end
  return { language = interactive_classes[name] and name or nil, options = options, code = text }
end

--- The code of a cell. R splits a cell's code in pieces when results come in
--- between, so this puts them together again.
---@param cell pandoc.Div
---@return Code
local function cell_code(cell)
  local all = { options = "", code = "" }
  local pieces = pandoc.List()
  cell:walk({
    CodeBlock = function(block)
      if block.classes:includes("cell-code") then
        local piece = read_code(block)
        all.language = all.language or piece.language
        all.options = all.options .. piece.options
        pieces:insert(piece.code)
      end
    end
  })
  all.code = table.concat(pieces, "\n")
  return all
end

--- The cell with its code and results. Code that shows its fences and options
--- (`echo: fenced`) shows only the code.
---@param cell pandoc.Div
---@return pandoc.Div
local function result_cell(cell)
  return cell:walk({
    CodeBlock = function(block)
      if not block.classes:includes("cell-code") then return nil end
      local piece = read_code(block)
      if not piece.language then return nil end
      block.text = piece.code
      block.classes = block.classes:filter(function(class)
        return class ~= "markdown" and class ~= piece.language
      end)
      block.classes:insert(1, piece.language)
      return block
    end
  })
end

--- The cell as it is written in the document, without its results.
---@param cell pandoc.Div
---@return pandoc.Div|nil
local function source_cell(cell)
  local all = cell_code(cell)
  if not all.language then return nil end
  local source = "```{" .. all.language .. "}\n" .. all.options .. all.code .. "\n```"
  return pandoc.Div(
    { pandoc.CodeBlock(source, pandoc.Attr("", { "markdown", "cell-code" })) },
    pandoc.Attr("", { "cell" })
  )
end

--- Options for how Quarto renders a cell. They mean nothing to one that runs
--- in the browser.
---@param name string
---@return boolean
local function is_for_rendering(name)
  local rendering = { echo = true, eval = true, include = true, cache = true, execution_count = true }
  return rendering[name] or name:match("^layout") ~= nil or name:match("^data%-") ~= nil or name:find(".", 1, true) ~= nil
end

--- What the result of a cell says about its options: Quarto has already used
--- the label, the caption and the size of a figure.
---@param cell pandoc.Div
---@param set fun(name: string, value: any)
local function read_result(cell, set)
  local label = cell.identifier:match("^cell%-(%a.*)$")
  local caption
  if quarto._quarto then
    quarto._quarto.ast.walk(cell, {
      FloatRefTarget = function(float)
        label = label or float.identifier
        caption = caption or pandoc.utils.stringify(float.caption_long or "")
      end
    })
  end
  set("label", label)

  local images = pandoc.List()
  cell:walk({ Image = function(image) images:insert(image) end })
  if #images ~= 1 then return end
  local image = images[1]
  set("fig-cap", caption or pandoc.utils.stringify(image.caption))
  set("fig-alt", image.attributes["fig-alt"])

  local width = image.attributes.width
  if not width then return end
  local pixels = tonumber(width)
  -- knitr writes 96 pixels for an inch. Jupyter crops figures, so there the
  -- picture doesn't tell its size.
  if pixels and not image.attributes.height then
    local found, size = pcall(function()
      local _, contents = pandoc.mediabag.fetch(image.src)
      return pandoc.image.size(assert(contents))
    end)
    if found then
      set("fig-width", string.format("%.4g", pixels / 96))
      set("fig-height", string.format("%.4g", pixels / 96 * size.height / size.width))
    end
    set("out-width", width .. "px")
  elseif not pixels then
    set("out-width", width)
  end
end

--- Whether an attribute is for the block itself, not for its cells.
---@param name string
---@return boolean
local function is_for_block(name)
  return name == "switch-with" or name == "tabs" or name == "group" or name:match("^title%-") ~= nil
end

--- The options for the interactive copy of a cell, as `#|` lines. Those on the
--- block win over those of the cell.
---@param cell pandoc.Div
---@param written string The options that the cell shows with `echo: fenced`
---@param block table<string, string> The attributes of the block
---@return string
local function interactive_options(cell, written, block)
  local names, values = pandoc.List(), {}
  local function set(name, value)
    value = value and pandoc.utils.stringify(value):gsub("%s+", " ") or ""
    if value == "" or is_for_rendering(name) then return end
    if not values[name] then names:insert(name) end
    values[name] = value
  end

  read_result(cell, set)
  for name, value in pairs(cell.attributes) do set(name, value) end
  for name, value in written:gmatch("#|%s*([^:\n]+):%s*([^\n]*)") do set(name, value) end
  for name, value in pairs(block) do
    if not is_for_block(name) then set(name, value) end
  end

  return table.concat(names:map(function(name) return "#| " .. name .. ": " .. values[name] .. "\n" end))
end

--- The cell as one that readers can run.
---@param cell pandoc.Div
---@param block table<string, string> The attributes of the block
---@return pandoc.CodeBlock|nil
local function interactive_cell(cell, block)
  local all = cell_code(cell)
  if not all.language then return nil end
  return pandoc.CodeBlock(
    interactive_options(cell, all.options, block) .. all.code,
    pandoc.Attr("", { interactive_classes[all.language], "cell-code" })
  )
end

--- Change every cell in some blocks, also those in a callout or a column. A
--- cell that can't be changed is left out.
---@param blocks pandoc.Blocks
---@param change fun(cell: pandoc.Div): pandoc.Block|nil
---@return pandoc.Blocks
local function change_cells(blocks, change)
  return pandoc.Blocks(blocks:walk({
    Div = function(div)
      if div.classes:includes("cell") then return change(div) or {} end
    end
  }))
end

--- The text around the cells for a second tab. Labels work once on a page, so
--- they stay in the first tab.
---@param blocks pandoc.Blocks
---@return pandoc.Blocks
local function without_labels(blocks)
  local function drop(element)
    if element.identifier ~= "" then
      element.identifier = ""
      return element
    end
  end
  return pandoc.Blocks(blocks:walk({ Div = drop, Header = drop, Span = drop, Image = drop, Link = drop }))
end

--- The cells of some blocks.
---@param blocks pandoc.Blocks
---@return pandoc.List
local function find_cells(blocks)
  local cells = pandoc.List()
  change_cells(blocks, function(cell)
    cells:insert(cell)
    return cell
  end)
  return cells
end

--- Whether a block has a button instead of tabs. It does unless something asks
--- for tabs, also by setting what only tabs have. The block goes first.
---@param block table<string, string> The attributes of the block
---@return boolean
local function has_button(block)
  local choice = block["switch-with"] and read_switch(block["switch-with"])
    or (block.tabs or block.group) and "tabs"
    or settings.switch_with
    or (settings.tabs or settings.group) and "tabs"
    or "button"
  return choice == "button"
end

--- The results, with a button that shows the cells in their place.
---@param result pandoc.Blocks
---@param interactive pandoc.Blocks
---@param block table<string, string> The attributes of the block
---@return pandoc.Div
local function with_button(result, interactive, block)
  quarto.doc.add_html_dependency({
    name = "panelize",
    version = "0.0.3",
    scripts = { "panelize.js" },
    stylesheets = { "panelize.css" }
  })
  return pandoc.Div({
    pandoc.Div(result, pandoc.Attr("", { "panelize-original" })),
    pandoc.Div(interactive, pandoc.Attr("", { "panelize-copy" }, { hidden = "hidden" }))
  }, pandoc.Attr("", { "panelize-swap" }, {
    ["data-try"] = block["title-try"] or settings.button.try,
    ["data-back"] = block["title-back"] or settings.button.back
  }))
end

---@param div pandoc.Div
local function panelize(div)
  local to_source = div.classes:includes("to-source")
  if not (to_source or div.classes:includes("to-webr") or div.classes:includes("to-pyodide")) then
    return nil
  end

  local content = pandoc.Blocks(div.content)
  local cells = find_cells(content)
  local usable = cells:filter(function(cell) return cell_code(cell).language ~= nil end)
  if #usable < #cells then
    local hidden = cells:find_if(function(cell) return cell_code(cell).code == "" end)
    warn(
      hidden
        and "A cell shows only its results, because its code is hidden, as it is by default on slides and dashboards. "
          .. "Show the code with `echo: true`, or add `keep-hidden: true` to the document to hide it next to the results only."
        or "A cell shows only its results, because it isn't in R or Python."
    )
  end
  if #usable == 0 then return nil end

  ---@type table<string, fun(): pandoc.Blocks>
  local contents = {
    result = function() return change_cells(content, result_cell) end,
    source = function() return pandoc.Blocks(usable:map(source_cell)) end,
    interactive = function()
      return change_cells(content, function(cell) return interactive_cell(cell, div.attributes) end)
    end
  }

  -- Cells only run on a page with JavaScript
  local can_run = quarto.doc.is_format("html:js")
  if not to_source and can_run and has_button(div.attributes) then
    return with_button(contents.result(), without_labels(contents.interactive()), div.attributes)
  end

  local names = pandoc.List(
    div.attributes.tabs and read_tabs(div.attributes.tabs)
      or to_source and { "result", "source" }
      or settings.tabs
      or { "result", "interactive" }
  )
  if not can_run then
    names = names:filter(function(name) return name ~= "interactive" end)
  end
  if #names == 0 then names:insert("result") end
  if #names == 1 then return contents[names[1]]() end

  local function tab(name)
    return name == "interactive" and names:includes("result") and without_labels(contents[name]()) or contents[name]()
  end
  if quarto.Tabset then
    return quarto.Tabset({
      level = 3,
      tabs = names:map(function(name)
        return quarto.Tab({ title = div.attributes["title-" .. name] or settings.titles[name], content = tab(name) })
      end),
      attr = pandoc.Attr("", { "panel-tabset" }, { group = div.attributes.group or settings.group })
    })
  end

  -- Quarto 2 makes the tabs from headings later on, as it does for authors.
  local tabs = pandoc.Blocks({})
  for _, name in ipairs(names) do
    local title = div.attributes["title-" .. name] or settings.titles[name]
    tabs:insert(pandoc.Header(3, pandoc.Inlines(type(title) == "string" and { pandoc.Str(title) } or title)))
    tabs:extend(tab(name))
  end
  return pandoc.Div(tabs, pandoc.Attr("", { "panel-tabset" }, { group = div.attributes.group or settings.group }))
end

return { { Meta = read_settings }, { Div = panelize } }
