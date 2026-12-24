--- Runs after all other filters. An interactive cell that is still plain code
--- by then was not picked up by quarto-webr or quarto-pyodide.

---@type table<string, string>
local filters = { ["{webr-r}"] = "webr", ["{pyodide-python}"] = "pyodide" }

---@type table<string, boolean>
local reported = {}

return {
  {
    CodeBlock = function(block)
      for class, filter in pairs(filters) do
        if block.classes:includes(class) and not reported[filter] then
          reported[filter] = true
          quarto.log.warning(
            "[panelize] Readers can't run the cells in the Interactive tab yet. "
              .. "Install the " .. filter .. " extension and list it after panelize, such as `filters: [panelize, " .. filter .. "]`."
          )
        end
      end
    end
  }
}
