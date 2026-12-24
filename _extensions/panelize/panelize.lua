--- Show the cells of a marked block in tabs: their results next to their
--- source (`.to-source`), or next to cells that readers can run (`.to-webr`
--- and `.to-pyodide`).

---@alias Language "r"|"python"

--- The class that quarto-webr or quarto-pyodide looks for on a cell
---@type table<Language, string>
local interactive_classes = { r = "{webr-r}", python = "{pyodide-python}" }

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
  quarto._quarto.ast.walk(cell, {
    FloatRefTarget = function(float)
      label = label or float.identifier
      caption = caption or pandoc.utils.stringify(float.caption_long or "")
    end
  })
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
  for name, value in pairs(block) do set(name, value) end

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

---@param first pandoc.Blocks
---@param title string Title of the second tab
---@param second pandoc.Blocks
local function tabset(first, title, second)
  return quarto.Tabset({
    level = 3,
    tabs = pandoc.List({
      quarto.Tab({ title = "Result", content = first }),
      quarto.Tab({ title = title, content = second })
    }),
    attr = pandoc.Attr("", { "panel-tabset" })
  })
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
    quarto.log.warning(
      "[panelize] A cell shows only in the Result tab: panelize needs R or Python code that isn't hidden with `echo: false`."
    )
  end
  if #usable == 0 then return nil end

  local results = change_cells(content, result_cell)
  if to_source then
    return tabset(results, "Source", pandoc.Blocks(usable:map(source_cell)))
  end
  -- Cells only run on a page with JavaScript
  if not quarto.doc.is_format("html:js") then return results end
  local interactive = change_cells(content, function(cell) return interactive_cell(cell, div.attributes) end)
  return tabset(results, "Interactive", without_labels(interactive))
end

return { { Div = panelize } }
