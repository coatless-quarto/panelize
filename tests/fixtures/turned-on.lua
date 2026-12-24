-- Stands in for quarto-webr: turns the cells for webR into something else
function CodeBlock(block)
  if block.classes:includes("{webr-r}") then return pandoc.RawBlock("html", "<div>an editor</div>") end
end
