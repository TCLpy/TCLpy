# ==============================================================================
# gen_page.tcl — Single-file HTML + Theme + Component + Plugin Generator
# Style: Functional, zero-dependency, single-file HTML by default
# ==============================================================================

lua_exec {
    local M = {}

    local void_tags = {
        br = true, hr = true, img = true, input = true, link = true, meta = true
    }

    local function escape_html(s)
        if s == nil then return "" end
        return tostring(s)
            :gsub("&", "&amp;")
            :gsub("<", "&lt;")
            :gsub(">", "&gt;")
            :gsub('"', "&quot;")
    end

    local function sorted_keys(tbl)
        local keys = {}
        for k in pairs(tbl) do
            if type(k) == "string" then
                table.insert(keys, k)
            end
        end
        table.sort(keys)
        return keys
    end

    local function collect_children(props, out)
        for _, v in ipairs(props) do
            if type(v) == "table" then
                collect_children(v, out)
            elseif v ~= nil then
                table.insert(out, tostring(v))
            end
        end
    end

    local function make_tag(name)
        return function(props)
            props = props or {}
            local attrs = {}
            for _, k in ipairs(sorted_keys(props)) do
                local v = props[k]
                if v ~= nil and v ~= false then
                    if v == true then
                        table.insert(attrs, string.format(" %s", k))
                    else
                        table.insert(attrs, string.format(' %s="%s"', k, escape_html(v)))
                    end
                end
            end
            local attr_str = table.concat(attrs)
            if void_tags[name] then
                return string.format("<%s%s>", name, attr_str)
            end
            local children = {}
            collect_children(props, children)
            return string.format("<%s%s>%s</%s>", name, attr_str, table.concat(children), name)
        end
    end

    -- Raw HTML tag helper (for pre-escaped/trusted markup)
    local H = setmetatable({}, {
        __index = function(_, k)
            return make_tag(k)
        end
    })

    -- Escaped text helper
    local function text(s)
        return escape_html(s)
    end

    -- --------------------------------------------------------------------------
    -- LAYER 2: COMPONENTS
    -- --------------------------------------------------------------------------
    local function heading(title_str, level)
        local lvl = level or "h2"
        return H[lvl] { class = "comp-heading", text(title_str) }
    end

    local function card(opts)
        opts = opts or {}
        local body_parts = {}
        if opts.heading then
            table.insert(body_parts, H.div { class = "card-head", heading(opts.heading, "h2") })
        end
        local inner = {}
        collect_children(opts, inner)
        table.insert(body_parts, H.div { class = "card-body", table.concat(inner) })
        return H.section {
            class = opts.class and ("card " .. opts.class) or "card",
            id = opts.id,
            table.concat(body_parts)
        }
    end

    local function toolbar(opts)
        opts = opts or {}
        local inner = {}
        collect_children(opts, inner)
        return H.div {
            class = opts.class and ("toolbar " .. opts.class) or "toolbar",
            id = opts.id,
            table.concat(inner)
        }
    end

    local function data_table(opts)
        opts = opts or {}
        local headers = opts.headers or {}
        local rows = opts.rows or {}

        local ths = {}
        for _, h_label in ipairs(headers) do
            table.insert(ths, H.th { text(h_label) })
        end

        local trs = {}
        for _, r in ipairs(rows) do
            local tds = {}
            for _, cell in ipairs(r) do
                table.insert(tds, H.td { text(cell) })
            end
            table.insert(trs, H.tr { table.concat(tds) })
        end

        return H.div {
            class = "table-wrap",
            H.table {
                class = opts.class and ("data-table " .. opts.class) or "data-table",
                id = opts.id,
                H.thead { H.tr { table.concat(ths) } },
                H.tbody { table.concat(trs) }
            }
        }
    end

    local function modal(opts)
        opts = opts or {}
        local modal_id = opts.id or "app-modal"
        local title_str = opts.title or "Details"
        local inner = {}
        collect_children(opts, inner)

        return H.div {
            id = modal_id,
            class = "modal-backdrop",
            ["aria-hidden"] = "true",
            H.div {
                class = "modal-box",
                role = "dialog",
                H.div {
                    class = "modal-header",
                    H.h3 { text(title_str) },
                    H.button {
                        type = "button",
                        class = "btn modal-close",
                        ["data-close-modal"] = modal_id,
                        "×"
                    }
                },
                H.div { class = "modal-body", table.concat(inner) }
            }
        }
    end

    -- --------------------------------------------------------------------------
    -- THEME TOKENS & BASE CSS
    -- --------------------------------------------------------------------------
    local function theme_css(theme_name)
        local is_light = (theme_name == "light")
        local bg = is_light and "#f6f7f9" or "#121212"
        local surface = is_light and "#ffffff" or "#1c1d20"
        local surface_2 = is_light and "#eef1f5" or "#25272c"
        local fg = is_light and "#16181d" or "#e6e8ec"
        local muted = is_light and "#5c6370" or "#9aa0ac"
        local border = is_light and "#d8dde6" or "#2f333b"
        local accent = is_light and "#0b6bcb" or "#4ec9b0"

        return string.format([[
:root {
  --bg: %s;
  --surface: %s;
  --surface-2: %s;
  --fg: %s;
  --muted: %s;
  --border: %s;
  --accent: %s;
}
* { box-sizing: border-box; }
body {
  margin: 0;
  background: var(--bg);
  color: var(--fg);
  font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif;
  line-height: 1.5;
}
#app-header, #app-main, #app-footer {
  max-width: 960px;
  margin: 0 auto;
  padding: 16px;
}
#app-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  border-bottom: 1px solid var(--border);
}
.app-title { margin: 0; font-size: 1.15rem; color: var(--accent); }
.toolbar {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-bottom: 14px;
}
.input, .btn {
  border: 1px solid var(--border);
  border-radius: 6px;
  padding: 8px 12px;
  font-size: 0.92rem;
  background: var(--surface-2);
  color: var(--fg);
}
.input { flex: 1 1 220px; }
.btn { cursor: pointer; font-weight: 600; }
.btn:hover { border-color: var(--accent); }
.card {
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: 8px;
  padding: 16px;
  margin-bottom: 14px;
}
.card-head { margin-bottom: 10px; border-bottom: 1px solid var(--border); padding-bottom: 6px; }
.comp-heading { margin: 0; font-size: 1.05rem; }
.table-wrap { overflow-x: auto; }
.data-table { width: 100%%; border-collapse: collapse; font-size: 0.9rem; }
.data-table th, .data-table td {
  text-align: left;
  padding: 8px 10px;
  border-bottom: 1px solid var(--border);
}
.modal-backdrop {
  display: none;
  position: fixed;
  inset: 0;
  background: rgba(0, 0, 0, 0.65);
  align-items: center;
  justify-content: center;
  padding: 16px;
  z-index: 50;
}
.modal-backdrop.is-open { display: flex; }
.modal-box {
  width: 100%%;
  max-width: 520px;
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: 8px;
  padding: 16px;
}
.modal-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 10px;
}
.modal-header h3 { margin: 0; }
.toast-stack {
  position: fixed;
  right: 16px;
  bottom: 16px;
  display: flex;
  flex-direction: column;
  gap: 8px;
  z-index: 60;
}
.toast-item {
  background: var(--surface-2);
  color: var(--fg);
  border-left: 4px solid var(--accent);
  border-top: 1px solid var(--border);
  border-right: 1px solid var(--border);
  border-bottom: 1px solid var(--border);
  border-radius: 6px;
  padding: 10px 14px;
  font-size: 0.88rem;
  box-shadow: 0 6px 20px rgba(0, 0, 0, 0.25);
}
#app-footer {
  color: var(--muted);
  font-size: 0.82rem;
  border-top: 1px solid var(--border);
  margin-top: 24px;
}
%s
]], bg, surface, surface_2, fg, muted, border, accent, opts_extra_css or "")
    end

    -- --------------------------------------------------------------------------
    -- LAYER 3: PLUGINS
    -- --------------------------------------------------------------------------
    local plugins = {
        search = [[
APP.plugins.search = {
  init() {
    const inputs = document.querySelectorAll("[data-filter-target]");
    inputs.forEach((input) => {
      const sel = input.getAttribute("data-filter-target");
      const container = document.querySelector(sel);
      if (!container) return;
      input.addEventListener("input", () => {
        const q = input.value.trim().toLowerCase();
        const items = container.querySelectorAll("[data-searchable], tr");
        items.forEach((el) => {
          if (el.parentElement && el.parentElement.tagName === "THEAD") return;
          const match = !q || el.textContent.toLowerCase().includes(q);
          el.style.display = match ? "" : "none";
        });
      });
    });
  }
};
]],
        modal = [[
APP.plugins.modal = {
  open(id) {
    const el = document.getElementById(id);
    if (!el) return;
    el.classList.add("is-open");
    el.setAttribute("aria-hidden", "false");
  },
  close(id) {
    const el = document.getElementById(id);
    if (!el) return;
    el.classList.remove("is-open");
    el.setAttribute("aria-hidden", "true");
  },
  init() {
    document.addEventListener("click", (ev) => {
      const openBtn = ev.target.closest("[data-open-modal]");
      if (openBtn) {
        this.open(openBtn.getAttribute("data-open-modal"));
        return;
      }
      const closeBtn = ev.target.closest("[data-close-modal]");
      if (closeBtn) {
        this.close(closeBtn.getAttribute("data-close-modal"));
        return;
      }
      if (ev.target.classList && ev.target.classList.contains("modal-backdrop")) {
        ev.target.classList.remove("is-open");
        ev.target.setAttribute("aria-hidden", "true");
      }
    });
  }
};
]],
        toast = [[
APP.plugins.toast = {
  ensureStack() {
    let stack = document.getElementById("app-toast-stack");
    if (!stack) {
      stack = document.createElement("div");
      stack.id = "app-toast-stack";
      stack.className = "toast-stack";
      document.body.appendChild(stack);
    }
    return stack;
  },
  show(msg, ms = 2400) {
    const stack = this.ensureStack();
    const el = document.createElement("div");
    el.className = "toast-item";
    el.textContent = String(msg);
    stack.appendChild(el);
    setTimeout(() => {
      el.remove();
    }, ms);
  },
  init() {
    this.ensureStack();
    document.addEventListener("click", (ev) => {
      const btn = ev.target.closest("[data-toast]");
      if (btn) {
        this.show(btn.getAttribute("data-toast"));
      }
    });
  }
};
]]
    }

    local function render_plugins(selected)
        local chunks = {}
        for _, name in ipairs(selected or {}) do
            if plugins[name] then
                table.insert(chunks, plugins[name])
            end
        end
        return table.concat(chunks, "\n")
    end

    -- --------------------------------------------------------------------------
    -- LAYER 1: BASE TEMPLATE (`page`)
    -- --------------------------------------------------------------------------
    function M.page(spec)
        spec = spec or {}
        local title_str = spec.title or "Untitled Tool"
        local theme_name = spec.theme or "dark"
        local plugin_list = spec.plugins or {}
        local content_html = table.concat(spec.content or {})
        local footer_str = spec.footer or "Generated single-file tool"

        local runtime_boot = [[
window.APP = window.APP || { plugins: {} };
APP.init = function() {
  Object.keys(APP.plugins).forEach((name) => {
    const p = APP.plugins[name];
    if (p && typeof p.init === "function") {
      p.init();
    }
  });
};
]]
        local plugin_js = render_plugins(plugin_list)
        local boot_call = [[
if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", () => APP.init());
} else {
  APP.init();
}
]]

        return "<!DOCTYPE html>" .. H.html {
            lang = spec.lang or "en",
            H.head {
                H.meta { charset = "utf-8" },
                H.meta { name = "viewport", content = "width=device-width, initial-scale=1" },
                H.title { text(title_str) },
                H.style { theme_css(theme_name) }
            },
            H.body {
                H.header {
                    id = "app-header",
                    H.h1 { class = "app-title", text(title_str) },
                    spec.header_right or ""
                },
                H.main {
                    id = "app-main",
                    content_html
                },
                H.footer {
                    id = "app-footer",
                    text(footer_str)
                },
                H.script { runtime_boot .. "\n" .. plugin_js .. "\n" .. boot_call }
            }
        }
    end

    -- Expose DSL helpers into a clean builder table for specs
    function M.build_example()
        return M.page {
            title = "New Tool",
            theme = "dark",
            plugins = { "search", "modal", "toast" },
            content = {
                toolbar {
                    H.input {
                        type = "search",
                        class = "input",
                        placeholder = "Filter items...",
                        ["data-filter-target"] = "#items-card"
                    },
                    H.button {
                        type = "button",
                        class = "btn",
                        ["data-open-modal"] = "info-modal",
                        "Open Modal"
                    },
                    H.button {
                        type = "button",
                        class = "btn",
                        ["data-toast"] = "Action triggered",
                        "Notify"
                    }
                },
                card {
                    id = "items-card",
                    heading = "Hello World",
                    H.p { ["data-searchable"] = "1", text("Alpha item — ready for local tool workflows.") },
                    H.p { ["data-searchable"] = "1", text("Beta item — single-file HTML output.") }
                },
                modal {
                    id = "info-modal",
                    title = "Tool Info",
                    H.p { text("Self-contained single-file page generated from Lua + Tcl.") }
                }
            }
        }
    end

    _G.PAGE_GEN = M
}

proc write_html {filename html_str} {
    set ch [open $filename "w"]
    fconfigure $ch -encoding utf-8
    puts -nonewline $ch $html_str
    close $ch
    return $filename
}

set out_file "new_tool.html"
if {[info exists ::argc] && [info exists ::argv] && $::argc >= 1} {
    set candidate [lindex $::argv 0]
    if {$candidate ne ""} {
        set out_file $candidate
    }
} elseif {[info exists argc] && [info exists argv] && $argc >= 1} {
    set candidate [lindex $argv 0]
    if {$candidate ne ""} {
        set out_file $candidate
    }
}

set html_out [lua_eval {PAGE_GEN.build_example()}]
write_html $out_file $html_out
puts "Wrote $out_file ([string length $html_out] bytes)"