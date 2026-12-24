-- panelize tests. Run from the repo root: quarto pandoc lua path/to/qtest.lua
-- The fixtures run R and Python through knitr, so they need R with rmarkdown
-- and a python3 on the PATH (no reticulate).
local t = require("qtest")

--- The HTML of one tab: from its tab pane to the next tab pane or the end of
--- the tabset.
---@param html string
---@param id string Tab pane id, e.g. "tabset-1-2"
---@return string
local function tab(html, id)
  local start = html:find('<div id="' .. id .. '"', 1, true)
  t.ok(start, "the page has tab " .. id)
  local stop = html:find('<div id="tabset-', start + 1, true)
    or html:find('<div class="tabset-margin-container">', start + 1, true)
  return html:sub(start, stop and stop - 1 or #html)
end

--- The text of the interactive cells in some HTML, in order.
---@param html string
---@return string[]
local function interactive_cells(html)
  local cells = {}
  for code in html:gmatch('<pre class="{%a+%-%a+} cell%-code"><code>(.-)</code></pre>') do
    cells[#cells + 1] = code:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"')
  end
  return cells
end

--- The text of some HTML, without tags (code is split into highlighting spans).
---@param html string
---@return string
local function text(html)
  return (html:gsub("<[^>]*>", ""):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&amp;", "&"))
end

t.test(".to-source: a Result tab with the cleaned code and its outputs, and a Source tab with the cell as written", function()
  local r = t.render("source.qmd", "html")
  r:succeeded()
  t.count(r.text, '<div class="panel-tabset">', 2)
  t.in_order(r.text, { ">Result</a>", ">Source</a>" })

  local result = tab(r.text, "tabset-1-1")
  t.not_contains(text(result), "```")
  t.not_contains(text(result), "#|")
  t.in_order(text(result), { "1 + 1\n\nplot(1:10)", "[1] 2" })
  t.contains(result, "<figure")
  -- Highlighted as R, though `echo: fenced` shows the cell as Markdown
  t.contains(result, "sourceCode r ")

  -- Only the source, in one block: the results are in the other tab
  local source = tab(r.text, "tabset-1-2")
  t.contains(text(source), "```{r}\n#| eval: true\n1 + 1\n\nplot(1:10)\n```")
  t.contains(source, "sourceCode markdown")
  t.not_contains(text(source), "[1] 2")
  t.not_contains(source, "<figure")
end)

-- Regression: the second tab was built without the cell's content, so it
-- came out empty.
t.test("the second tab is never empty", function()
  local source = tab(t.render("source.qmd", "html").text, "tabset-2-2")
  t.contains(text(source), "```{r}\nx <- 3\nx\n```")
  local interactive = tab(t.render("webr.qmd", "html").text, "tabset-1-2")
  t.contains(interactive, "1 + 1")
end)

-- Regression (0.0.2): only one output made it into the Result tab, and graphs
-- were left out.
t.test(".to-webr: the Result tab keeps every code piece with its output, plot included; the Interactive tab is one webR cell", function()
  local r = t.render("webr.qmd", "html")
  r:succeeded()
  t.in_order(r.text, { ">Result</a>", ">Interactive</a>" })
  local result = tab(r.text, "tabset-1-1")
  t.in_order(text(result), { "1 + 1", "[1] 2", "plot(1:10)" })
  t.in_order(result, { "plot", "<figure" })

  local interactive = tab(r.text, "tabset-1-2")
  local cells = interactive_cells(interactive)
  t.eq(#cells, 1)
  t.eq(cells[1], "#| fig-width: 7\n#| fig-height: 5\n#| out-width: 672px\n1 + 1\nplot(1:10)")
end)

t.test(".to-pyodide: the Result tab has the output; the Interactive tab is one Pyodide cell", function()
  local r = t.render("pyodide.qmd", "html")
  r:succeeded()
  t.in_order(text(tab(r.text, "tabset-1-1")), { "print(x)", "[1, 2]" })
  t.count(tab(r.text, "tabset-1-2"),
    '<pre class="{pyodide-python} cell-code"><code>x = [1, 2]\nprint(x)</code></pre>', 1)
end)

-- Regression: only the first cell of a block was kept, and all text was lost.
t.test("a block keeps all of its cells and its text, in both tabs", function()
  local r = t.render("several.qmd", "html")
  r:succeeded()
  local result = text(tab(r.text, "tabset-1-1"))
  t.in_order(result, { "Text before", "a <- 1", "[1] 1", "Text between", "a + 1", "still here", "[1] 2", "no code" })
  t.not_contains(result, "```")

  local interactive = tab(r.text, "tabset-1-2")
  t.count(interactive, '<pre class="{webr-r} cell-code">', 2)
  t.in_order(text(interactive), { "Text before", "a <- 1\na", "Text between", "a + 1\nmessage(" })
  t.not_contains(text(interactive), "[1] 2")
end)

t.test("a cell without code can't become interactive, and says so", function()
  local r = t.render("several.qmd", "html")
  t.contains(r.log, "echo: true")
  t.contains(r.log, "keep-hidden: true")
  t.not_contains(text(tab(r.text, "tabset-1-2")), "no code")
end)

t.test("text that looks like an option stays in the code", function()
  local r = t.render("several.qmd", "html")
  t.contains(text(tab(r.text, "tabset-2-1")), 'x <- c("#| not an option",\n  "b")')
  t.contains(text(tab(r.text, "tabset-2-2")), "#| fig-width: 4\nx <- c(")
end)

t.test("a block without cells stays as it is", function()
  local r = t.render("several.qmd", "html")
  t.count(r.text, '<div class="panel-tabset">', 2)
  t.contains(r.text, "Nothing to convert.")
end)

t.test("where nothing can run, such as Markdown and PDF, only the results show", function()
  local r = t.render("several.qmd", "gfm")
  r:succeeded()
  t.not_contains(r.text, "webr-r")
  t.not_contains(r.text, "Interactive")
  t.in_order(r.text, { "Text before", "a <- 1", "[1] 1", "Text between" })
end)

-- Regression: every option was lost, so an interactive cell could not run on
-- its own, keep its own variables or describe its plot.
t.test("an interactive cell gets the options, caption, alt text and figure size of its cell", function()
  local r = t.render("options.qmd", "html")
  r:succeeded()
  t.eq(interactive_cells(r.text)[1], table.concat({
    "#| label: fig-squares",
    "#| fig-cap: Squares, drawn by R",
    "#| fig-alt: Ten points that curve upwards",
    "#| fig-width: 5",
    "#| fig-height: 3",
    "#| out-width: 480px",
    "#| envir: squares",
    "#| autorun: true",
    "x <- 1:10",
    "plot(x, x^2)"
  }, "\n"))
end)

t.test("options that a cell shows with `echo: fenced` are used as written, without those for rendering", function()
  local cell = interactive_cells(t.render("options.qmd", "html").text)[2]
  t.contains(cell, "#| warning: false\n")
  t.count(cell, "#| out-width: ", 1)
  t.contains(cell, "#| out-width: 50%\n")
  t.not_contains(cell, "eval")
end)

t.test("options on the block go to all of its interactive cells and win", function()
  local cells = interactive_cells(t.render("options.qmd", "html").text)
  t.eq(cells[3], "#| envir: own\n#| fig-width: 4\n#| read-only: true\n1 + 1")
  t.eq(cells[4], "#| envir: own\n#| fig-width: 4\n#| read-only: true\n2 + 2")
end)

t.test("a cell that ran in Jupyter keeps its label", function()
  local cells = interactive_cells(t.render("options.qmd", "html").text)
  t.eq(cells[5], "#| label: totals\n#| envir: sums\nsum([1, 2])")
end)

--- The titles of the tabs in some HTML, in order, one list per tabset.
---@param html string
---@return string[]
local function tab_titles(html)
  local sets = {}
  for nav in html:gmatch('<ul class="nav nav%-tabs".-</ul>') do
    local titles = {}
    for title in nav:gmatch('role="tab"[^>]*>(.-)</a>') do titles[#titles + 1] = text(title) end
    sets[#sets + 1] = table.concat(titles, " | ")
  end
  return sets
end

t.test("the document chooses the tabs, their order and their titles", function()
  local r = t.render("tabs.qmd", "html")
  r:succeeded()
  t.eq(tab_titles(r.text)[1], "Try it | Expected output")
  t.contains(text(tab(r.text, "tabset-1-1")), "1 + 1")
  t.not_contains(text(tab(r.text, "tabset-1-1")), "[1] 2")
  t.contains(text(tab(r.text, "tabset-1-2")), "[1] 2")
  -- `.to-source` keeps its own tabs
  t.eq(tab_titles(r.text)[2], "Expected output | Source")
end)

t.test("a block chooses its own tabs, and only cell options reach its cells", function()
  local r = t.render("tabs.qmd", "html")
  t.eq(tab_titles(r.text)[3], "What R says | Try it | Source")
  t.eq(interactive_cells(r.text)[2], "#| autorun: true\n3 + 3")
end)

t.test("tabs in a group switch together", function()
  local r = t.render("tabs.qmd", "html")
  t.count(r.text, '<div class="panel-tabset" data-group="code">', 2)
  t.count(r.text, '<div class="panel-tabset" data-group="own">', 1)
end)

t.test("a single tab shows its content without a tabset", function()
  local r = t.render("tabs.qmd", "html")
  t.eq(#tab_titles(r.text), 3)
  t.eq(interactive_cells(r.text)[3], "4 + 4")
  t.not_contains(r.text, "[1] 8")
end)

t.test("a tab that doesn't exist is left out with a warning", function()
  local r = t.render("tabs.qmd", "html")
  t.contains(r.log, "sauce")
  t.contains(r.text, "[1] 10")
end)

--- The HTML of the blocks with a button, up to the next one.
---@param html string
---@return string[]
local function swaps(html)
  local found = {}
  for start in html:gmatch('()<div class="panelize%-swap"') do
    found[#found + 1] = html:sub(start, (html:find('<div class="panelize-swap"', start + 1, true) or #html + 1) - 1)
  end
  return found
end

t.test("a block shows its results, with the cell for its button out of sight", function()
  local r = t.render("button.qmd", "html")
  r:succeeded()
  local swap = swaps(r.text)[1]
  t.in_order(swap, { 'data-try="Try it"', '<div class="panelize-original">', "<figure", '<div class="panelize-copy" hidden' })
  t.eq(interactive_cells(swap)[1]:match("[^\n]*$"), "plot(1:10)")
  -- The label works once, and the text shows on both sides
  t.count(r.text, 'id="fig-line"', 1)
  t.count(swap, "Text before the cell.", 2)
  t.count(r.text, "panelize.js", 1)
end)

t.test("the document and the block choose the words on the button", function()
  local block = swaps(t.render("button.qmd", "html").text)[2]
  t.in_order(block, { "panelize-swap", 'panelize-original' })
  t.contains(block, 'data-try="Change it"')
  t.contains(block, 'data-back="Undo"')
  t.eq(interactive_cells(block)[1], "2 + 2")
  local document = swaps(t.render("button-titles.qmd", "html").text)[1]
  t.contains(document, 'data-try="Run it yourself"')
  t.contains(document, 'data-back="Show the result again"')
end)

t.test("a block has tabs if it asks for them, or sets something that only tabs have", function()
  local r = t.render("button.qmd", "html")
  t.eq(#swaps(r.text), 3)
  local titles = tab_titles(r.text)
  t.eq(titles[1], "Result | Interactive")
  t.eq(titles[2], "Result | Interactive")
  t.eq(titles[3], "Result | Source")
  t.contains(r.text, 'data-group="own"')
end)

t.test("a way to switch that doesn't exist comes with a warning", function()
  local r = t.render("button.qmd", "html")
  t.contains(r.log, "lever")
  t.eq(interactive_cells(swaps(r.text)[3])[1], "5 + 5")
end)

t.test("slides have the button, and Markdown only has the results", function()
  t.eq(#swaps(t.render("button.qmd", "revealjs").text), 3)
  local markdown = t.render("button.qmd", "gfm").text
  t.not_contains(markdown, "panelize-")
  t.count(markdown, "5 + 5", 1)
end)

t.test("cells that no filter turned on come with a warning that says which filter is missing", function()
  local r = t.render("plain.qmd", "html")
  r:succeeded()
  t.contains(r.log, "filters: [panelize, webr]")
  t.contains(r.log, "filters: [panelize, pyodide]")
end)

t.test("no warning when a later filter turned the cells on, or when there are none", function()
  local on = t.render("turned-on.qmd", "html")
  t.contains(on.text, "an editor")
  t.not_contains(on.log, "filters: [panelize")
  t.not_contains(t.render("plain.qmd", "gfm").log, "filters: [panelize")
end)

t.test("with `keep-hidden`, hidden code shows only in the other tabs", function()
  local r = t.render("hidden.qmd", "html")
  r:succeeded()
  t.contains(tab(r.text, "tabset-1-1"), "cell-code hidden")
  t.contains(tab(r.text, "tabset-1-1"), "[1] 2")
  t.eq(interactive_cells(r.text)[1], "1 + 1")
  t.contains(text(tab(r.text, "tabset-1-3")), "```{r}\n1 + 1\n```")
  t.not_contains(tab(r.text, "tabset-1-3"), "cell-code hidden")
end)
