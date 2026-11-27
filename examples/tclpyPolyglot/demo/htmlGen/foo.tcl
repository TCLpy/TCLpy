lua_exec {

    local void_tags = { br=true, hr=true, img=true, input=true, link=true, meta=true }

    local function escape(s)
        return tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;")
    end

    local function tag(name)
        return function(props)
            local attrs, children = {}, {}
            for k, v in pairs(props) do
                if type(k) == "string" then
                    table.insert(attrs, string.format(' %s="%s"', k, escape(v)))
                else
                    table.insert(children, tostring(v))
                end
            end
            local attr_str = table.concat(attrs)
            if void_tags[name] then
                return string.format("<%s%s>", name, attr_str)
            end
            return string.format("<%s%s>%s</%s>", name, attr_str, table.concat(children), name)
        end
    end

    -- Create tag helpers dynamically via metatable
    local H = setmetatable({}, { __index = function(_, k) return tag(k) end })

    -- Usage
    local function page_template(title_text, items)
        local list_items = {}
        for _, item in ipairs(items) do
            table.insert(list_items, H.li { item })
        end

        return "<!DOCTYPE html>" .. H.html { lang = "en",
            H.head { H.title { title_text } },
            H.body {
                H.h1 { title_text },
                H.ul(list_items)
            }
        }
    end

    print(page_template("Shopping List", {"Apples", "Bread", "Coffee"}))
}