local function styled(style, inlines)
  return pandoc.Div({pandoc.Para(inlines)}, pandoc.Attr("", {}, {["custom-style"] = style}))
end

function Pandoc(doc)
  if FORMAT ~= "docx" then
    return doc
  end

  local missing = pandoc.List()
  local figure_count = 0
  local student = pandoc.utils.stringify(doc.meta.student)
  doc = doc:walk({
    Header = function(heading)
      if heading.level <= 2 and heading.classes:includes("unlisted") then
        heading.level = 3
        return heading
      end
    end,
    Div = function(div)
      if not div.identifier:match("^fig%-") then
        return nil
      end
      figure_count = figure_count + 1
      local asset = pandoc.utils.stringify(div.content[1]):match("%.%.?/(assets/[%w%._/%-]+%.png)")
      local caption = div.content[2]
      assert(asset and caption and caption.t == "Para", "Неверно задано место рисунка " .. div.identifier)
      local landscape = div.classes:includes("landscape")
      local blocks = pandoc.List()
      if landscape then
        blocks:insert(pandoc.Para("__THESIS_LANDSCAPE_START__"))
      end
      local file = io.open(asset, "rb")
      local description = pandoc.utils.stringify(caption)
      if file then
        file:close()
        local image = pandoc.Image({pandoc.Str(description)}, asset)
        blocks:insert(styled("Thesis Figure", {image}))
        local tool = landscape and "Oracle SQL Developer Data Modeler" or "клиента mysql"
        caption.content:extend({pandoc.Space(), pandoc.Str("(выполнен обучающимся " .. student ..
          " с использованием " .. tool .. ")")})
      else
        missing:insert(asset)
        blocks:insert(styled("Thesis Figure", {pandoc.Str("[Место для рисунка: " .. asset .. "]")}))
      end
      blocks:insert(styled("Caption", caption.content))
      if landscape then
        blocks:insert(pandoc.Para("__THESIS_LANDSCAPE_END__"))
      end
      return pandoc.Div(blocks, pandoc.Attr(div.identifier))
    end,
  })

  assert(figure_count > 0, "В тексте не найдены места для обязательных рисунков")
  if #missing > 0 then
    local message = "Отсутствуют обязательные изображения (" .. #missing .. "):\n  " ..
      table.concat(missing, "\n  ")
    if doc.meta["thesis-final"] == true then
      error(message, 0)
    end
    io.stderr:write(message .. "\n")
  end
  return doc
end
