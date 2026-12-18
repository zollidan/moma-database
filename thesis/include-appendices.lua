local thesis_dir = pandoc.path.directory(PANDOC_SCRIPT_FILE)
local listings = {
  ["sql/01_schema.sql"] = true,
  ["sql/02_indexes.sql"] = true,
  ["sql/03_views.sql"] = true,
  ["sql/04_triggers.sql"] = true,
  ["sql/05_procedures.sql"] = true,
  ["sql/06_seed.sql"] = true,
  ["sql/07_queries.sql"] = true,
}

local literature = "Научная и учебная литература"
local group_titles = {
  report = "Нормативные документы и стандарты",
  book = literature,
  ["article-journal"] = literature,
  webpage = "Электронные ресурсы",
}

local function include_listing(block)
  local source = block.attributes["include-sql"]
  if not source then
    return nil
  end
  assert(listings[source], "Недопустимый источник листинга: " .. source)
  local filename = pandoc.path.join({thesis_dir, "..", source})
  local file = assert(io.open(filename, "rb"))
  block.text = file:read("*a"):gsub("\r\n", "\n")
  file:close()
  block.attributes["include-sql"] = nil
  return block
end

local function page_break(heading)
  if not heading.classes:includes("appendix") then
    return nil
  end
  if FORMAT == "docx" then
    local br = '<w:p><w:r><w:br w:type="page"/></w:r></w:p>'
    return {pandoc.RawBlock("openxml", br), heading}
  end
  if FORMAT:match("^html") then
    heading.attributes.style = "break-before: page; page-break-before: always"
    return heading
  end
end

function Pandoc(doc)
  local bibliography = pandoc.List({
    pandoc.Header(1, "Список использованных источников", pandoc.Attr("bibliography")),
    pandoc.Div({}, pandoc.Attr("refs")),
  })

  local position = #doc.blocks + 1
  for index, block in ipairs(doc.blocks) do
    if block.t == "Header" and block.classes:includes("appendix") then
      position = index
      break
    end
  end
  doc.blocks:insert(position, bibliography[2])
  doc.blocks:insert(position, bibliography[1])

  local groups = {}
  for _, reference in ipairs(pandoc.utils.references(doc)) do
    local id = pandoc.utils.stringify(reference.id)
    local kind = pandoc.utils.stringify(reference.type)
    groups["ref-" .. id] = assert(group_titles[kind], "Нет группы для источника: " .. id)
  end

  doc = pandoc.utils.citeproc(doc)
  doc = doc:walk({
    Div = function(div)
      if div.identifier ~= "refs" then
        return nil
      end
      local blocks = pandoc.List()
      local previous
      for _, entry in ipairs(div.content) do
        local group = assert(groups[entry.identifier], "Нет группы для записи библиографии")
        if group ~= previous then
          blocks:insert(pandoc.Header(2, group, pandoc.Attr("", {"unlisted", "unnumbered"})))
          previous = group
        end
        blocks:insert(entry)
      end
      div.content = blocks
      bibliography[2] = div
      return div
    end,
  })

  if doc.meta["bibliography-only"] == true then
    local blocks = pandoc.List({bibliography[1]})
    for _, block in ipairs(bibliography[2].content) do
      if block.t == "Div" then
        blocks:extend(block.content)
      else
        blocks:insert(block)
      end
    end
    doc.blocks = blocks
    return doc
  end
  return doc:walk({CodeBlock = include_listing, Header = page_break})
end
