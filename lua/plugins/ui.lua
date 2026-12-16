local km = vim.keymap
local api = vim.api

-- dashboard-nvim 会把「最近项目」列表用 vim.inspect 序列化进缓存文件（默认
-- stdpath('cache')/dashboard/cache），下次启动时再用 assert(loadstring(data)) 读回来。
-- 这里有两个会导致启动直接报错的坑：
--   1. Neovim 0.11+ 允许 LSP 的 root_dir 是函数（|lsp-root_dir()|），而
--      dashboard.events 取的是 client.config.root_dir，序列化后变成 "<function 1>"，
--      生成的 Lua 语法非法 → 下次启动报 unexpected symbol near '<'。
--   2. 缓存一旦坏了，hyper.lua 的 assert(loadstring(...)) 会在 VimEnter 抛错。
-- 下面这段在插件加载前跑：校验缓存，坏了就只保留其中的字符串项重写。
local function sanitize_dashboard_cache()
    local path = vim.fs.joinpath(vim.fn.stdpath('cache'), 'dashboard', 'cache')
    local file = io.open(path, 'r')
    if not file then
        return
    end
    local data = file:read('*a')
    file:close()
    if not data or data == '' or loadstring(data) then
        return
    end
    -- 只保留合法字符串项，丢掉 <function N> 这类非序列化值
    local items = {}
    for s in data:gmatch('"([^"\\]*)"') do
        items[#items + 1] = '"' .. s .. '"'
    end
    local handle = io.open(path, 'w')
    if handle then
        handle:write('return { ' .. table.concat(items, ', ') .. ' }')
        handle:close()
    end
end

sanitize_dashboard_cache()

return {
    {
        'nvim-tree/nvim-tree.lua',
        keys = {
            { "<space>q", "<cmd>NvimTreeFindFileToggle<cr>", { noremap = true, silent = true }, desc = "Nvim Tree" }
        },
        config = function()
            local glyphs = require("common").glyphs
            local on_attach = function(bufnr)
                local tree_api = require('nvim-tree.api')

                tree_api.config.mappings.default_on_attach(bufnr)

                local function opts(desc)
                    return { desc = 'nvim-tree: ' .. desc, buffer = bufnr, noremap = true, silent = true, nowait = true }
                end

                km.del('n', "<C-e>", { buffer = bufnr })
                km.del('n', "<C-x>", { buffer = bufnr })
                km.set('n', '<C-s>', tree_api.node.open.horizontal, opts('Open: Horizontal Split'))
            end
            require("nvim-tree").setup({
                on_attach = on_attach,
                sync_root_with_cwd = true,
                respect_buf_cwd = true,
                sort_by = "name",
                view = {
                    centralize_selection = true,
                    preserve_window_proportions = true,
                },
                renderer = {
                    group_empty = false,
                    icons = {
                        glyphs = {
                            modified = glyphs["modified"],
                            git = {
                                unstaged = glyphs["modified"],
                                staged = glyphs["added"],
                                unmerged = glyphs["unmerged"],
                                renamed = glyphs["renamed"],
                                untracked = glyphs["untracked"],
                                deleted = glyphs["deleted"],
                                ignored = glyphs["ignored"],
                            },
                        },
                    }
                },
                git = {
                    enable = true,
                    ignore = false,
                    show_on_dirs = true,
                    show_on_open_dirs = true,
                    timeout = 400,
                },
                modified = {
                    enable = true,
                    show_on_dirs = true,
                    show_on_open_dirs = true,
                },
                update_focused_file = {
                    enable = true,
                    update_root = true,
                    ignore_list = {},
                },
                filters = {
                    dotfiles = true,
                    git_clean = false,
                    no_buffer = false,
                    custom = {},
                    exclude = {},
                },
            })

            -- nvim-tree 的 watcher 在 Event:destroy 里只 fs_event:stop() 不 close()，
            -- 切换根目录(update_focused_file/change_root)销毁旧 explorer 时每个目录泄漏
            -- 一个已停止的 libuv 句柄，用久了会积几千个。这里在 setup 后给 Event 类补上 close，
            -- 保留目录监听（外部改动自动刷新），同时不再泄漏句柄。
            local function fix_nvim_tree_watcher_close()
                local ok, watcher = pcall(require, 'nvim-tree.watcher')
                if not ok or not watcher.Watcher then
                    return
                end
                -- Event 是 module 内 local 类：从 Watcher.create 的 upvalue 取到它
                local Event
                for i = 1, 16 do
                    local name, value = debug.getupvalue(watcher.Watcher.create, i)
                    if not name then
                        break
                    end
                    if name == 'Event' and type(value) == 'table' and value.destroy and value.start then
                        Event = value
                        break
                    end
                end
                if not Event or Event._close_patched then
                    return
                end
                local orig_destroy = Event.destroy
                Event.destroy = function(self, message)
                    local handle = self.fs_event
                    orig_destroy(self, message)
                    if handle and not handle:is_closing() then
                        handle:close()
                    end
                end
                local orig_start = Event.start
                Event.start = function(self)
                    local started = orig_start(self)
                    if not started then
                        local handle = self.fs_event
                        if handle and not handle:is_closing() then
                            handle:close()
                        end
                        self.fs_event = nil
                    end
                    return started
                end
                Event._close_patched = true
            end
            fix_nvim_tree_watcher_close()

            api.nvim_set_hl(0, "NvimTreeCursorLine", { bg = require("common").colors.NvimTreeCursorLineBg })
            api.nvim_set_hl(0, "NvimTreeNormal", { link = 'Normal' })
            api.nvim_set_hl(0, "NvimTreeWinSeparator", { link = 'CustomBorder' })
            api.nvim_set_hl(0, "NvimTreeEndOfBuffer", { link = 'EndOfBuffer' })
            local prev = { new_name = "", old_name = "" } -- Prevents duplicate events
            vim.api.nvim_create_autocmd("User", {
                pattern = "NvimTreeSetup",
                callback = function()
                    local events = require("nvim-tree.api").events
                    events.subscribe(events.Event.NodeRenamed, function(data)
                        if prev.new_name ~= data.new_name or prev.old_name ~= data.old_name then
                            data = data
                            Snacks.rename.on_rename_file(data.old_name, data.new_name)
                        end
                    end)
                end,
            })
        end
    },
    {
        'glepnir/dashboard-nvim',
        event = "VimEnter",
        config = function()
            -- 替换 dashboard.events.register_lsp_root：原实现直接写 client.config.root_dir，
            -- 该字段可以是函数（见文件顶部说明），会把 "<function 1>" 写进缓存。
            -- 这里改用已解析的 client.root_dir，并且只接受字符串项、写入时全程 pcall。
            local events = require('dashboard.events')
            events.register_lsp_root = function(path)
                api.nvim_create_autocmd('VimLeavePre', {
                    callback = function()
                        local projects = {}
                        local function add(dir)
                            if type(dir) == 'string' and dir ~= '' and not vim.tbl_contains(projects, dir) then
                                projects[#projects + 1] = dir
                            end
                        end
                        for _, client in ipairs(vim.lsp.get_clients()) do
                            add(client.root_dir)
                            add(client.config and client.config.root_dir)
                            for _, folder in ipairs(client.workspace_folders or {}) do
                                add(folder.name)
                            end
                        end
                        if #projects == 0 then
                            return
                        end
                        local file = io.open(path, 'r+')
                        if not file then
                            return
                        end
                        local data = file:read('*a') or ''
                        file:close()
                        local ok, dump = pcall(loadstring, data)
                        local prev = {}
                        if ok and type(dump) == 'function' then
                            local ok2, list = pcall(dump)
                            if ok2 and type(list) == 'table' then
                                prev = list
                            end
                        end
                        if #prev > 10 then
                            prev = vim.list_slice(prev, 10)
                        end
                        local keep = {}
                        for _, v in ipairs(prev) do
                            if type(v) == 'string' and not vim.tbl_contains(projects, v) then
                                keep[#keep + 1] = v
                            end
                        end
                        vim.list_extend(keep, projects)
                        local handle = io.open(path, 'w')
                        if handle then
                            handle:write('return ' .. vim.inspect(keep))
                            handle:close()
                        end
                    end,
                })
            end

            require('dashboard').setup {
                theme = 'hyper', --  t theme = 'hyper',
                config = {
                    week_header = {
                        enable = true,
                    },
                    project = {
                        action = function(path)
                            vim.fn.chdir(path)
                            require('telescope').extensions.file_browser.file_browser()
                        end,
                    },
                    shortcut = {
                        {
                            desc = ' Empty',
                            group = 'Statement',
                            action = "enew",
                            key = 'e',
                        },
                        {
                            desc = 'ﮮ Update',
                            group = '@property',
                            action = 'Lazy update',
                            key = 'u',
                        },
                        {
                            desc = ' File Browser',
                            group = 'Constant',
                            action = function()
                                require('telescope').extensions.file_browser.file_browser()
                            end,
                            key = 'f',
                        },
                        {
                            desc = ' Smart Files',
                            group = 'Constant',
                            action = require("common").get_tele_smartfile,
                            key = 's',
                        },
                        {
                            desc = ' Projects',
                            group = 'Special',
                            action = require("common").get_tele_project,
                            key = 'i',
                        },
                        {
                            desc = '老Quit',
                            group = 'Label',
                            action = "quit",
                            key = 'q',
                        },
                    },
                },
            }

            api.nvim_set_hl(0, "DashboardProjectTitle", { link = "Special" })
            api.nvim_set_hl(0, "DashboardProjectTitleIcon", { link = "Special" })
            api.nvim_set_hl(0, "DashboardProjectIcon", { link = "Special" })

            api.nvim_set_hl(0, "DashboardMruTitle", { link = "Number" })
            api.nvim_set_hl(0, "DashboardMruIcon", { link = "Number" })
        end
    },
    {
        'stevearc/dressing.nvim',
        event = "VeryLazy",
        opts = {},
    },
    {
        "rcarriga/nvim-notify",
        lazy = true,
        config = function()
            local glyphs = require("common").glyphs
            local latest_win_id = 0
            local scroll_to_bottom = function(win, buf)
                if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf then
                    return
                end
                local content_line_cnt = api.nvim_buf_line_count(buf)
                local win_height = api.nvim_win_get_height(win)
                local scroll_interal_millisec = 30

                local func = nil
                func = function(cnt)
                    if api.nvim_win_is_valid(win) then
                        api.nvim_win_set_cursor(win, { content_line_cnt - cnt, 0 })
                    else
                        return
                    end

                    if cnt > 0 then
                        vim.defer_fn(function()
                            func(cnt - math.ceil(cnt / 10))
                        end, scroll_interal_millisec)
                    end
                end

                if content_line_cnt > win_height then
                    func(win_height)
                end
            end

            require("notify").setup({
                background_colour = require("common").colors.CustomBorderBg,
                fps = 30,
                icons = {
                    DEBUG = glyphs["debug"],
                    ERROR = glyphs["error"],
                    INFO = glyphs["info"],
                    TRACE = glyphs["trace"],
                    WARN = glyphs["warn"],
                },
                level = 2,
                minimum_width = 50,
                max_height = vim.o.lines - 4,
                max_width = vim.o.columns,
                render = "default",
                stages = "fade_in_slide_out",
                timeout = 5000,
                top_down = true,
                on_open = function(win)
                    latest_win_id = win
                    local buf = api.nvim_win_get_buf(win)
                    api.nvim_buf_attach(buf, false, {
                        on_lines = function()
                            vim.defer_fn(function()
                                scroll_to_bottom(win, buf)
                            end, 100)
                        end
                    })

                    scroll_to_bottom(win, buf)
                end,
            })


            local notifyClear = function()
                local wins = api.nvim_tabpage_list_wins(0)
                for _, v in pairs(wins) do
                    local buf = api.nvim_win_get_buf(v)
                    local ft = api.nvim_buf_get_option(buf, 'filetype')
                    if ft == "notify" then api.nvim_win_close(v, false) end
                end
            end

            api.nvim_create_user_command(
                "NotifyClear",
                notifyClear,
                {})

            km.set('n', "<c-[>", function()
                vim.cmd("mode")
                notifyClear()
            end, { noremap = true, silent = true, desc = "refresh screen" })

            vim.keymap.set({ "n", "v", "i" }, "<c-p>", function()
                if api.nvim_win_is_valid(latest_win_id) then
                    api.nvim_set_current_win(latest_win_id)
                end
            end, { silent = true, desc = "Goto Latest Notify Window" })
            require("telescope").load_extension("notify")
        end
    },
    {
        "folke/noice.nvim",
        enabled = true,
        event = "VeryLazy",
        dependencies = {
            -- if you lazy-load any plugin below, make sure to add proper `module="..."` entries
            "MunifTanjim/nui.nvim",
            -- OPTIONAL:
            --   `nvim-notify` is only needed, if you want to use the notification view.
            --   If not available, we use `mini` as the fallback
            "rcarriga/nvim-notify",
        },
        config = function()
            require("noice").setup {
                lsp = {
                    progress = {
                        enabled = false,
                    },
                    hover = {
                        enabled = false
                    },
                    signature = {
                        enabled = false,
                    },
                    documentation = {
                        view = false,
                    },
                    message = {
                        enabled = true,
                        view = "notify",
                        opts = {},
                    },
                    -- override markdown rendering so that **cmp** and other plugins use **Treesitter**
                    override = {
                        ["vim.lsp.util.convert_input_to_markdown_lines"] = false,
                        ["vim.lsp.util.stylize_markdown"] = false,
                        ["cmp.entry.get_documentation"] = false,
                    },
                },
                -- you can enable a preset for easier configuration
                presets = {
                    -- you can enable a preset by setting it to true, or a table that will override the preset config
                    -- you can also add custom presets that you can enable/disable with enabled=true
                    bottom_search = true,          -- use a classic bottom cmdline for search
                    command_palette = true,        -- position the cmdline and popupmenu together
                    long_message_to_split = false, -- long messages will be sent to a split
                    inc_rename = false,            -- enables an input dialog for inc-rename.nvim
                    lsp_doc_border = false,        -- add a border to hover docs and signature help
                },
                cmdline = {
                    enabled = true,         -- enables the Noice cmdline UI
                    view = "cmdline_popup", -- view for rendering the cmdline. Change to `cmdline` to get a classic cmdline at the bottom,option cmdline_popup
                    opts = {},              -- global options for the cmdline. See section on views
                    format = {
                        -- conceal: (default=true) This will hide the text in the cmdline that matches the pattern.
                        -- view: (default is cmdline view)
                        -- opts: any options passed to the view
                        -- icon_hl_group: optional hl_group for the icon
                        -- title: set to anything or empty string to hide
                        cmdline = { pattern = "^:", icon = "", lang = "vim" },
                        search_down = { kind = "search", pattern = "^/", icon = " ", lang = "regex" },
                        search_up = { kind = "search", pattern = "^%?", icon = " ", lang = "regex" },
                        filter = { pattern = "^:%s*!", icon = "$", lang = "bash" },
                        lua = { pattern = "^:%s*lua%s+", icon = require("common").glyphs["lua"], lang = "lua" },
                        help = { pattern = "^:%s*he?l?p?%s+", icon = "" },
                        input = {}, -- Used by input()
                        -- lua = false, -- to disable a format, set to `false`
                    },
                },
                messages = {
                    enabled = true,            -- enables the Noice messages UI
                    view = "notify",           -- default view for messages
                    view_error = "notify",     -- view for errors
                    view_warn = "notify",      -- view for warnings
                    view_history = "messages", -- view for :messages
                    view_search = false,       -- view for search count messages. Set to `false` to disable
                },
                popupmenu = {
                    enabled = false, -- enables the Noice popupmenu UI
                    ---@type 'nui'|'cmp'
                    backend = "nui", -- backend to use to show regular cmdline completions
                    -- Icons for completion item kinds (see defaults at noice.config.icons.kinds)
                    kind_icons = {}, -- set to `false` to disable icons
                },
                redirect = {
                    view = "popup",
                    filter = { event = "msg_show" },
                },
                routes = {
                    {
                        filter = { event = "msg_show", kind = "search_count" },
                        opts = { skip = true },
                    },
                },
                commands = {
                    history = {
                        -- options for the message history that you get with `:Noice`
                        view = "split",
                        opts = { enter = true, format = "details" },
                        filter = {
                            any = {
                                { event = "notify" },
                                { error = true },
                                { warning = true },
                                { event = "msg_show", kind = { "" } },
                                { event = "lsp",      kind = "message" },
                            },
                        },
                    },
                    -- :Noice last
                    last = {
                        view = "popup",
                        opts = { enter = true, format = "details" },
                        filter = {
                            any = {
                                { event = "notify" },
                                { error = true },
                                { warning = true },
                                { event = "msg_show", kind = { "" } },
                                { event = "lsp",      kind = "message" },
                            },
                        },
                        filter_opts = { count = 1 },
                    },
                    -- :Noice errors
                    errors = {
                        -- options for the message history that you get with `:Noice`
                        view = "popup",
                        opts = { enter = true, format = "details" },
                        filter = { error = true },
                        filter_opts = { reverse = true },
                    },
                },
                notify = {
                    -- Noice can be used as `vim.notify` so you can route any notification like other messages
                    -- Notification messages have their level and other properties set.
                    -- event is always "notify" and kind can be any log level as a string
                    -- The default routes will forward notifications to nvim-notify
                    -- Benefit of using Noice for this is the routing and consistent history view
                    enabled = true,
                    view = "notify",
                },
            }

            require("lualine-ext").init_noice()
            require("telescope").load_extension("noice")
        end
    },
    {
        'MR-LLLLL/interestingwords.nvim',
        keys = {
            { "<leader>k", nil, mode = { "n", "v" }, desc = "Interestingwords Highlight" },
            { "<leader>m", nil, mode = { "n", "v" }, desc = "Interestingwords Search" },
            { "<leader>M", nil, mode = { "n" },      desc = "Interestingwords UnSearch" },
            { "n",         nil, mode = { "n", "v" } },
            { "N",         nil, mode = { "n", "v" } },
            { "?",         nil, mode = { "n", "v" } },
        },
        config = function()
            require("interestingwords").setup {
                colors = { '#6CBBDA', '#A4C5EA', '#DFDB72', '#ff5e63', '#ff9036', '#CF9292', '#BFA3DF', '#9999EA' },
                search_key = "<leader>m",
                color_key = "<leader>k",
            }

            local old = require("lualine").get_config()
            table.insert(old.sections.lualine_x, #old.sections.lualine_x, {
                require("interestingwords").lualine_get,
                cond = require("interestingwords").lualine_has,
                color = { fg = "#ff9e64" },
            })
            require("lualine").setup(old)
        end,
    },
    {
        "Mr-LLLLL/cool-chunk.nvim",
        event = { "CursorHold", "CursorHoldI" },
        config = function()
            require("cool-chunk").setup({
                context = {
                    jump_support_filetypes = { "lua", "python" }
                },
            })
        end,
    },
    -- {
    --     "RRethy/vim-illuminate",
    --     event = "CursorHold",
    --     config = function()
    --         require('illuminate').configure({
    --             modes_allowlist = { 'n', 'v', 'V', '' },
    --             filetypes_denylist = {},
    --             filetypes_allowlist = {
    --                 'python',
    --                 'go',
    --                 'rust',
    --                 'lua',
    --                 'json',
    --                 'yaml',
    --             },
    --         })
    --
    --         km.set("v", "<a-n>", require("illuminate").goto_next_reference,
    --             { noremap = true, silent = true, desc = "illuminate move to next reference" })
    --         km.set("v", "<a-p>", require("illuminate").goto_prev_reference,
    --             { noremap = true, silent = true, desc = "illuminate move to prev reference" })
    --         km.set("n", "<a-i>", require("illuminate").textobj_select,
    --             { noremap = true, silent = true, desc = "illuminate visual current node" })
    --     end
    -- },
    {
        'kevinhwang91/nvim-ufo',
        event = "VeryLazy",
        dependencies = 'kevinhwang91/promise-async',
        config = function()
            local handler = function(virtText, lnum, endLnum, width, truncate)
                local newVirtText = {}
                local suffix = ('  %d '):format(endLnum - lnum)
                local sufWidth = vim.fn.strdisplaywidth(suffix)
                local targetWidth = width - sufWidth
                local curWidth = 0
                for _, chunk in ipairs(virtText) do
                    local chunkText = chunk[1]
                    local chunkWidth = vim.fn.strdisplaywidth(chunkText)
                    if targetWidth > curWidth + chunkWidth then
                        table.insert(newVirtText, chunk)
                    else
                        chunkText = truncate(chunkText, targetWidth - curWidth)
                        local hlGroup = chunk[2]
                        table.insert(newVirtText, { chunkText, hlGroup })
                        chunkWidth = vim.fn.strdisplaywidth(chunkText)
                        -- str width returned from truncate() may less than 2nd argument, need padding
                        if curWidth + chunkWidth < targetWidth then
                            suffix = suffix .. (' '):rep(targetWidth - curWidth - chunkWidth)
                        end
                        break
                    end
                    curWidth = curWidth + chunkWidth
                end
                table.insert(newVirtText, { suffix, 'NonText' })
                return newVirtText
            end

            -- 纯 treesitter 方案，不依赖 LSP：ufo 的自动折叠只认 fold range 的 kind，
            -- 而 treesitter 的 folds 查询基本不含注释、indent 完全没有 kind。所以这里
            -- 自己用 treesitter 扫出整行注释块（kind=comment）和 import 块
            -- （kind=imports），再和 ufo 的 treesitter 折叠范围（函数/类等，kind 是
            -- 节点名，不在自动折叠列表里）合并；自动折叠只针对 imports + comment。
            local comment_queries = {}
            local import_queries = {}

            local comment_node_queries = {
                '((comment) @comment)',
                '[(line_comment) (block_comment)] @comment',
                '[(comment_line) (comment_block)] @comment',
            }

            -- 常见语言的 import 节点名；逐个试，解析失败的就跳过（各语言语法不同）。
            local import_node_types = {
                'import_statement',
                'import_from_statement',
                'future_import_statement',
                'import_declaration',
                'import_spec',
                'use_declaration',
                'extern_crate_declaration',
                'preproc_include',
                'namespace_use_declaration',
                'import_header',
                'using_directive',
            }

            local function get_comment_query(lang)
                local cached = comment_queries[lang]
                if cached ~= nil then
                    return cached or nil
                end
                comment_queries[lang] = false
                for _, query in ipairs(comment_node_queries) do
                    local ok, parsed = pcall(vim.treesitter.query.parse, lang, query)
                    if ok and parsed then
                        comment_queries[lang] = parsed
                        return parsed
                    end
                end
                return nil
            end

            local function get_import_queries(lang)
                local cached = import_queries[lang]
                if cached ~= nil then
                    return cached
                end
                local queries = {}
                for _, node_type in ipairs(import_node_types) do
                    local ok, parsed = pcall(vim.treesitter.query.parse, lang,
                        '(' .. node_type .. ') @import')
                    if ok and parsed then
                        table.insert(queries, parsed)
                    end
                end
                import_queries[lang] = queries
                return queries
            end

            -- rows -> ranges：连续行合并，单行不成 fold（foldminlines=1 要求 ≥2 行）。
            local function rows_to_ranges(rows, kind)
                local lines = vim.tbl_keys(rows)
                table.sort(lines)
                local ranges = {}
                local start_row, end_row
                for _, row in ipairs(lines) do
                    if start_row and row == end_row + 1 then
                        end_row = row
                    else
                        if start_row and end_row > start_row then
                            table.insert(ranges, { startLine = start_row, endLine = end_row, kind = kind })
                        end
                        start_row, end_row = row, row
                    end
                end
                if start_row and end_row > start_row then
                    table.insert(ranges, { startLine = start_row, endLine = end_row, kind = kind })
                end
                return ranges
            end

            -- 注释块 + import 块。注释只认整行注释，行尾注释跳过，避免把代码行折进去。
            local function special_fold_ranges(bufnr)
                local ok, parser = pcall(vim.treesitter.get_parser, bufnr)
                if not ok or not parser then
                    return {}, {}
                end
                local ok_parse, trees = pcall(parser.parse, parser)
                if not ok_parse or not trees or not trees[1] then
                    return {}, {}
                end
                local root = trees[1]:root()

                local comment_rows = {}
                local comment_query = get_comment_query(parser:lang())
                if comment_query then
                    local line_cache = {}
                    for _, node in comment_query:iter_captures(root, bufnr) do
                        local start_row, start_col, end_row = node:range()
                        local line = line_cache[start_row]
                        if not line then
                            line = vim.api.nvim_buf_get_lines(bufnr, start_row, start_row + 1, false)[1] or ''
                            line_cache[start_row] = line
                        end
                        if start_col <= #(line:match('^%s*') or '') then
                            for row = start_row, end_row do
                                comment_rows[row] = true
                            end
                        end
                    end
                end

                local import_rows = {}
                for _, query in ipairs(get_import_queries(parser:lang())) do
                    for _, node in query:iter_captures(root, bufnr) do
                        local start_row, _, end_row = node:range()
                        for row = start_row, end_row do
                            import_rows[row] = true
                        end
                    end
                end

                return rows_to_ranges(comment_rows, 'comment'), rows_to_ranges(import_rows, 'imports')
            end

            -- ufo 自己的 treesitter 折叠范围，用来支持函数/类的手动折叠（za/zc/zM）；
            -- 这些 range 的 kind 是节点名，不会出现在自动折叠列表里。
            local function base_fold_ranges(bufnr)
                for _, name in ipairs({ 'treesitter', 'indent' }) do
                    local ok, ranges = pcall(require('ufo').getFolds, bufnr, name)
                    if ok and type(ranges) == 'table' and type(ranges.thenCall) ~= 'function' then
                        return ranges
                    end
                end
                return {}
            end

            -- 丢弃其它来源自带的注释/import 范围，统一用上面自己扫的，避免重复；
            -- 其余范围（函数/类/块）保留，但 kind 不在自动折叠列表里。
            local function merge_fold_ranges(base, comments, imports)
                local merged = {}
                for _, range in ipairs(base or {}) do
                    local kind = range.kind
                    if type(range.startLine) == 'number' and type(range.endLine) == 'number'
                        and kind ~= 'comment'
                        and not (type(kind) == 'string' and kind:match('^import')) then
                        table.insert(merged, range)
                    end
                end
                vim.list_extend(merged, comments)
                vim.list_extend(merged, imports)
                table.sort(merged, function(a, b)
                    return a.startLine == b.startLine and a.endLine < b.endLine
                        or a.startLine > b.startLine
                end)
                return merged
            end

            local function folding_provider(bufnr)
                local ok, comments, imports = pcall(special_fold_ranges, bufnr)
                if not ok or type(comments) ~= 'table' or type(imports) ~= 'table' then
                    comments, imports = {}, {}
                end
                return merge_fold_ranges(base_fold_ranges(bufnr), comments, imports)
            end

            require('ufo').setup({
                fold_virt_text_handler = handler,
                open_fold_hl_timeout = 150,
                -- 自动折叠 import 块和注释块；函数/类/region 都不在列表里，不会被自动折叠。
                close_fold_kinds_for_ft = {
                    default = {
                        'imports',
                        'comment',
                    }
                },
                preview = {
                    win_config = {
                        border = { '', '─', '', '', '', '─', '', '' },
                        winhighlight = 'Normal:Folded',
                        winblend = vim.g.custom_blend
                    },
                    mappings = {
                        scrollU = '<C-u>',
                        scrollD = '<C-d>',
                        jumpTop = '[',
                        jumpBot = ']'
                    }
                },
                provider_selector = function()
                    return { folding_provider }
                end
            })

            km.set('n', 'zR', require('ufo').openAllFolds)
            km.set('n', 'zM', require('ufo').closeAllFolds)
            km.set('n', 'zr', require('ufo').openFoldsExceptKinds)
            km.set('n', 'zm', require('ufo').closeFoldsWith)
            km.set('n', '[z', require('ufo').goPreviousClosedFold,
                { noremap = true, silent = true, desc = 'goto previous closed fold' })
            km.set('n', ']z', require('ufo').goNextClosedFold,
                { noremap = true, silent = true, desc = 'goto next closed fold' })

            vim.api.nvim_set_hl(0, "Folded", { link = 'Normal' })
        end
    }
}
