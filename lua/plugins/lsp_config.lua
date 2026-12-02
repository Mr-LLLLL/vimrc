local api = vim.api

local m = {}

local function set_lsp()
    local on_attach = require("common").lsp_on_attach
    local lsp_flags = require("common").lsp_flags
    local capabilities = require("common").lsp_capabilities()

    vim.lsp.config('lua_ls', {
        on_attach = on_attach,
        capabilities = capabilities,
        flags = lsp_flags,
        cmd = { "lua-language-server" },
        filetypes = { "lua" },
        log_level = 2,
        single_file_support = true,
        settings = {
            Lua = {
                runtime = {
                    -- Tell the language server which version of Lua you're using (most likely LuaJIT in the case of Neovim)
                    version = 'LuaJIT',
                    path = { 'lua/?.lua', 'lua/?/init.lua' },
                },
                diagnostics = {
                    -- Get the language server to recognize the `vim` global
                    globals = { 'vim' },
                },
                workspace = {
                    -- 只索引当前工作区，不加载 VIMRUNTIME / 插件目录（会撑到 2GB+）
                    library = {},
                    checkThirdParty = false,
                    maxPreload = 1000,
                    preloadFileSize = 500,
                },
                hint = { enable = false },
                -- Do not send telemetry data containing a randomized but unique identifier
                telemetry = {
                    enable = false,
                },
            },
        },
    })
    vim.lsp.enable("lua_ls")


    vim.lsp.config('buf_ls', {
        on_attach = on_attach,
        capabilities = capabilities,
        flags = lsp_flags,
        cmd = { "buf", "beta", "lsp", "--timeout=0", "--log-format=text" },
        filetypes = { "proto" },
        single_file_support = true,
    })
    vim.lsp.enable("buf_ls")

    vim.lsp.config('jsonls', {
        on_attach = on_attach,
        capabilities = capabilities,
        flags = lsp_flags,
        cmd = { "vscode-json-language-server", "--stdio" },
        filetypes = { "json", "jsonc" },
        init_options = { provideFormatter = true },
        single_file_support = true,
    })
    vim.lsp.enable("jsonls")

    vim.lsp.config('yamlls', {
        on_attach = on_attach,
        capabilities = capabilities,
        flags = lsp_flags,
        cmd = { "yaml-language-server", "--stdio" },
        filetypes = { "yaml", "yaml.docker-compose" },
        single_file_support = true,
        setting = {
            redhat = {
                telemetry = {
                    enabled = false
                }
            }
        }
    })
    vim.lsp.enable("yamlls")

    vim.lsp.config('taplo', {
        on_attach = on_attach,
        capabilities = capabilities,
        flags = lsp_flags,
        cmd = { "taplo", "lsp", "stdio" },
        filetypes = { "toml" },
        single_file_support = true,
    })
    vim.lsp.enable("taplo")

    vim.lsp.config('pyright', {
        on_attach = on_attach,
        capabilities = capabilities,
        flags = lsp_flags,
        cmd = { "pyright-langserver", "--stdio" },
        filetypes = { "python" },
        single_file_support = true,
        settings = {
            {
                python = {
                    analysis = {
                        autoSearchPaths = true,
                        diagnosticMode = "workspace",
                        useLibraryCodeForTypes = true
                    }
                }
            }
        }
    })
    vim.lsp.enable("pyright")

    vim.lsp.config('clangd', {
        on_attach = on_attach,
        capabilities = capabilities,
        flags = lsp_flags,
        cmd = { "clangd" },
        filetypes = { "c", "cpp", "objc", "objcpp", "cuda", --[[ "proto" ]] },
        single_file_support = true,
    })
    vim.lsp.enable("clangd")

    vim.lsp.config('bashls', {
        on_attach = on_attach,
        capabilities = capabilities,
        flags = lsp_flags,
        cmd = { "bash-language-server", "start" },
        cmd_env = { GLOB_PATTERN = "*@(.sh|.inc|.bash|.command)" },
        filetypes = { "sh" },
        single_file_support = true,
    })
    vim.lsp.enable("bashls")

    vim.lsp.config('vimls', {
        on_attach = on_attach,
        capabilities = capabilities,
        flags = lsp_flags,
        cmd = { "vim-language-server", "--stdio" },
        filetypes = { "vim" },
        init_options = {
            diagnostic = {
                enable = true
            },
            indexes = {
                count = 3,
                gap = 100,
                projectRootPatterns = { "runtime", "nvim", ".git", "autoload", "plugin" },
                runtimepath = true
            },
            isNeovim = true,
            iskeyword = "@,48-57,_,192-255,-#",
            runtimepath = "",
            suggest = {
                fromRuntimepath = true,
                fromVimruntime = true
            },
            vimruntime = ""
        },
        single_file_support = true,
    })
    vim.lsp.enable("vimls")

    vim.lsp.config('gradle_ls', {
        on_attach = on_attach,
        capabilities = capabilities,
        flags = lsp_flags,
        cmd = { "gradle-language-server" },
        filetypes = { "groovy" },
        init_options = {
            settings = {
                gradleWrapperEnabled = true
            }
        },
        single_file_support = true,
    })
    vim.lsp.enable("gradle_ls")
end

local function set_lsp_autocmd()
    local custom_lsp_autocmd = api.nvim_create_augroup("CustomLspAutocmd", { clear = true })
    api.nvim_create_autocmd(
        { 'BufWritePre' },
        {
            pattern = { "*" },
            callback = function(opt)
                if m.format_disable then
                    return
                end

                local clients = vim.lsp.get_clients({
                    bufnr = opt.buf,
                    method = "textDocument/formatting"
                })
                if #clients == 0 then
                    return
                end

                local format = function()
                    local ft = api.nvim_buf_get_option(0, 'filetype')
                    if ft == "go" then
                        require('go.format').goimports()
                    else
                        vim.lsp.buf.format({ async = false })
                    end
                end

                for _, client in ipairs(clients) do
                    if not client:is_stopped() then
                        format()
                        return
                    end
                end
            end,
            group = custom_lsp_autocmd,
        }
    )
    api.nvim_create_autocmd(
        { "BufEnter", "InsertLeave" },
        {
            pattern = { "*" },
            callback = function(opt)
                local clients = vim.lsp.get_clients({
                    bufnr = opt.buf,
                    method = "textDocument/codeLens"
                })
                if #clients == 0 then
                    return
                end

                for _, client in ipairs(clients) do
                    if not client:is_stopped() then
                        vim.lsp.codelens.enable(true, { bufnr = opt.buf })
                        return
                    end
                end
            end,
            group = custom_lsp_autocmd,
        }
    )
    api.nvim_create_user_command("Format", function()
        if api.nvim_buf_get_option(0, 'filetype') == "go" then
            require('go.format').goimports()
        else
            vim.lsp.buf.format({ async = false })
        end
    end, {})
    api.nvim_create_user_command("FormatEnable", function()
        m.format_disable = false
    end, {})
    api.nvim_create_user_command("FormatDisable", function()
        m.format_disable = true
    end, {})
    api.nvim_create_user_command("ToggleInlayHint", function()
        local ft = api.nvim_buf_get_option(0, 'filetype')
        if ft == "go" then
            require('go.inlay').toggle_inlay_hints()
        else
            vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({ bufnr = 0 }), { bufnr = 0 })
        end
    end, {})
    -- nvim 0.12 自带 `:lsp stop` / `:lsp restart`，但它们只动 client，不碰
    -- gopls 的共享 daemon（-remote=auto 的 serve 进程）。这里补一个彻底重启：
    --   1. 停掉当前 server 的所有 client（含其它 buffer、其它 root）
    --   2. 干掉共享 daemon，让下次启动拿到干净的 gopls
    --   3. 在当前 buffer 上重放 FileType，由 nvim 自己的 lsp.enable 回调
    --      重新起 client（root_dir 解析、事件挂载都走原生逻辑，不用再造一遍）
    -- 其它 buffer 的 client 不在这里恢复，切回去时 FileType 不会再触发，
    -- 所以补一个 BufEnter 钩子按需挂载。
    --   :LspRestart            重启当前 buffer 所用 server
    --   :LspRestart gopls      按名字（支持子串）重启所有同名 client
    --   :LspRestart 3          按 id 指定；gopls 共享 daemon，会连带本
    --                          session 里所有 gopls client 一起重启
    -- gopls 的 daemon 即使没有 client 也会残留，`:LspRestart gopls` 或在 go
    -- buffer 里直接 `:LspRestart` 都能把它清掉。
    local function lsp_alive(pid)
        return vim.fn.system({ "ps", "-p", tostring(pid), "-o", "pid=" }):find("%d") ~= nil
    end

    -- 只有重启 gopls 时才需要动共享 daemon；重启 lua_ls 等其它 server 时
    -- 顺手动 gopls daemon 纯属误伤。
    local function lsp_kill_daemons(names, targets)
        if not vim.tbl_contains(names, "gopls") then
            return 0
        end
        -- client.stop() 只是发起关闭，client 真正从 get_clients() 消失有延迟
        -- （-remote=auto 的代理进程还要退回 daemon）。本次要停的 targets 必须
        -- 排除，否则刚停完的 client 会一直挡着自己，daemon 永远杀不掉。已经
        -- 进入 stop 流程、尚未从 get_clients() 消失的 client 也不该挡路。
        local stopping = {}
        for _, client in ipairs(targets or {}) do
            stopping[client.id] = true
        end
        for _, client in ipairs(vim.lsp.get_clients({ name = "gopls" })) do
            if not stopping[client.id] and not client:is_stopped() then
                return 0
            end
        end
        -- 兜底：如果本 nvim 拉起的 -remote=auto 代理在等待窗口内还没退干净，
        -- daemon 一死它们就会以 exit code 2 退出并弹 WARN。再补一次 SIGTERM
        -- （signal 15 不会弹 WARN），保证 daemon 没有残留的“复活者”。
        local ppid = vim.fn.getpid()
        local function proxy_pids()
            local pids = {}
            for _, line in ipairs(vim.fn.systemlist("ps -eo pid,ppid,args")) do
                local pid, pp, args = line:match("^%s*(%d+)%s+(%d+)%s+(.*)$")
                if pid and tonumber(pp) == ppid and args
                    and args:find("gopls", 1, true) and args:find("-remote=auto", 1, true) then
                    pids[#pids + 1] = tonumber(pid)
                end
            end
            return pids
        end
        local proxies = proxy_pids()
        for _, pid in ipairs(proxies) do
            pcall(vim.uv.kill, pid, "sigterm")
        end
        if #proxies > 0 then
            vim.wait(1000, function()
                return #proxy_pids() == 0
            end, 25)
        end
        local daemons = {}
        -- 只杀本进程 XDG_RUNTIME_DIR 下的共享 daemon（同一用户的 nvim session 共用那个 socket）
        local run_dir = vim.env.XDG_RUNTIME_DIR
        for _, line in ipairs(vim.fn.systemlist("ps -eo pid,args")) do
            local pid, args = line:match("^%s*(%d+)%s+(.*)$")
            local socket = args and args:match("%-listen unix;(%S+)")
            if pid and socket and args:find("/gopls serve -listen", 1, true) then
                if not run_dir or socket:sub(1, #run_dir) == run_dir then
                    daemons[#daemons + 1] = { pid = tonumber(pid), socket = socket }
                end
            end
        end
        -- 强势杀死：直接 SIGKILL，不再先 SIGTERM 等它“体面”退出。gopls
        -- daemon 忙起来可能卡在关闭流程里，SIGTERM 会被拖住甚至忽略；daemon
        -- 是独立进程，不像 -remote=auto 代理那样会在 nvim 里留下退出记录，
        -- 所以直接 SIGKILL 不会弹 WARN。
        for _, d in ipairs(daemons) do
            pcall(vim.uv.kill, d.pid, "sigkill")
        end
        vim.wait(1000, function()
            for _, d in ipairs(daemons) do
                if lsp_alive(d.pid) then
                    return false
                end
            end
            return true
        end, 25)
        for _, d in ipairs(daemons) do
            -- 即便 pid 还挂着（例如僵尸进程/D 状态），也要把 socket 路径摘掉，
            -- 否则新 client 连不上/旧 daemon 继续挡路，表现为“杀不掉 gopls”。
            if d.socket then
                pcall(vim.uv.fs_unlink, d.socket)
            end
        end
        return #daemons
    end

    -- 解析参数：无参 = 当前 buffer 的 client 名字；有参 = 名字（子串兜底）或 client id
    local function lsp_collect_targets(fargs)
        local seen, targets, names = {}, {}, {}
        local function add(client)
            if client and not seen[client.id] and not client:is_stopped() then
                seen[client.id] = true
                targets[#targets + 1] = client
                if not vim.tbl_contains(names, client.name) then
                    names[#names + 1] = client.name
                end
            end
        end
        if #fargs == 0 then
            -- 无参：以当前 buffer 上的 client 名字为准，但停掉这些 server 的
            -- 全部 client（包括其它 buffer / 其它 root 的），这样才能真正
            -- 换掉共享 daemon。
            for _, client in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do
                add(client)
            end
            local wanted = vim.deepcopy(names)
            for _, client in ipairs(vim.lsp.get_clients()) do
                if vim.tbl_contains(wanted, client.name) then
                    add(client)
                end
            end
            return targets, names, {}
        end
        local clients, unmatched = vim.lsp.get_clients(), {}
        for _, arg in ipairs(fargs) do
            local id, matched = tonumber(arg), false
            if id then
                for _, client in ipairs(clients) do
                    if client.id == id then
                        add(client)
                        matched = true
                    end
                end
            else
                for _, client in ipairs(clients) do
                    if client.name == arg then
                        add(client)
                        matched = true
                    end
                end
                if not matched then
                    for _, client in ipairs(clients) do
                        if client.name:lower():find(arg:lower(), 1, true) then
                            add(client)
                            matched = true
                        end
                    end
                end
            end
            if not matched then
                unmatched[#unmatched + 1] = arg
            end
        end
        return targets, names, unmatched
    end

    api.nvim_create_user_command("LspRestart", function(opts)
        local bufnr = api.nvim_get_current_buf()
        local ft = api.nvim_get_option_value("filetype", { buf = bufnr })
        local targets, names, unmatched = lsp_collect_targets(opts.fargs)

        -- gopls 用共享 daemon，没法只重启其中一个 client：只要这次涉及 gopls，
        -- 就把本 session 里的 gopls client 全部算进 targets。否则按 id 重启时，
        -- 没停掉的 client 会让 daemon 检查跳过杀进程（表现为“杀不掉”），或者
        -- 在 daemon 消失后以 exit code 2 退出并弹 WARN。
        if vim.tbl_contains(names, "gopls") then
            local stopping = {}
            for _, client in ipairs(targets) do
                stopping[client.id] = true
            end
            for _, client in ipairs(vim.lsp.get_clients({ name = "gopls" })) do
                if not stopping[client.id] and not client:is_stopped() then
                    targets[#targets + 1] = client
                    stopping[client.id] = true
                end
            end
        end

        -- 没有 client 也要能清理残留 daemon：`:LspRestart gopls`，或在 go buffer
        -- 里 client 已经挂了的时候，直接杀 daemon，而不是只提示“没有 client”。
        local wants_gopls = vim.tbl_contains(names, "gopls")
            or (#targets == 0 and #opts.fargs == 0 and ft == "go" and vim.lsp.is_enabled("gopls"))
            or (function()
                for _, arg in ipairs(opts.fargs) do
                    if arg:lower() == "gopls" then
                        return true
                    end
                end
                return false
            end)()
        if #targets == 0 then
            if wants_gopls then
                local killed = lsp_kill_daemons({ "gopls" })
                m.lsp_needs_reattach = true
                local msg = string.format("LspRestart: no gopls client attached, killed %d daemon(s)", killed)
                -- go buffer 里没有 client 通常意味着启动失败了，重放一次 FileType
                -- 让 lsp.enable 重新解析 root 并起 client。
                if ft == "go" and vim.lsp.is_enabled("gopls") then
                    api.nvim_set_option_value("filetype", "", { buf = bufnr })
                    api.nvim_set_option_value("filetype", ft, { buf = bufnr })
                    msg = msg .. ", restarted go attach"
                end
                vim.notify(msg, vim.log.levels.INFO)
                return
            end
            if #unmatched > 0 then
                vim.notify("LspRestart: no running client matches '" .. table.concat(unmatched, " ") .. "'", vim.log.levels.INFO)
            else
                vim.notify("LspRestart: no client attached to current buffer", vim.log.levels.INFO)
            end
            return
        end

        for _, client in ipairs(targets) do
            -- gopls 的 -remote=auto 代理进程在正常 shutdown 时会打印
            -- "remote disconnected" 并以 exit code 2 退出，Neovim 会为此弹
            -- "client quit ... check log for errors" 的 WARN 并往 lsp.log 写
            -- ERROR。直接 terminate（SIGTERM，signal 15）既不会弹 WARN，
            -- 也不会把 stderr 写进 lsp.log；daemon 反正接下来要被换掉。
            pcall(client.stop, client, client.name == "gopls" and true or nil)
        end
        vim.wait(3000, function()
            for _, client in ipairs(targets) do
                if vim.lsp.get_client_by_id(client.id) then
                    return false
                end
            end
            return true
        end, 25)

        local killed = lsp_kill_daemons(names, targets)
        m.lsp_needs_reattach = true

        -- 重放 FileType，让 nvim 自己的 lsp.enable 回调给当前 buffer 重新起
        -- client。之后把 filetype 还原，避免改动 buffer 状态。
        local ft = api.nvim_get_option_value("filetype", { buf = bufnr })
        if ft ~= "" then
            api.nvim_set_option_value("filetype", "", { buf = bufnr })
            api.nvim_set_option_value("filetype", ft, { buf = bufnr })
        end

        local started = {}
        for _, name in ipairs(names) do
            local config = vim.lsp.config[name]
            local applies = config and (not config.filetypes or vim.tbl_contains(config.filetypes, ft))
            if not (config and applies and vim.lsp.is_enabled(name)) then
                started[#started + 1] = name .. "(skipped)"
            end
        end
        -- 等 client 真的 fold 到当前 buffer 上
        if #names > #started then
            local attached = vim.wait(5000, function()
                for _, name in ipairs(names) do
                    if vim.lsp.config[name] and #vim.lsp.get_clients({ bufnr = bufnr, name = name }) == 0 then
                        return false
                    end
                end
                return true
            end, 50)
            if not attached then
                started[#started + 1] = "(not attached yet; check :lsp log)"
            end
        end

        local msg = string.format(
            "LspRestart: stopped %d client(s), killed %d daemon(s), restarted in current buffer",
            #targets,
            killed
        )
        if #started > 0 then
            msg = msg .. " (" .. table.concat(started, ", ") .. ")"
        end
        if #unmatched > 0 then
            msg = msg .. " (no client named: " .. table.concat(unmatched, " ") .. ")"
        end
        vim.notify(msg, vim.log.levels.INFO)
    end, {
        nargs = "*",
        desc = "Stop all clients of the server, reclaim the gopls daemon, restart the client in the current buffer",
        complete = function(arglead)
            local items, seen = {}, {}
            for _, client in ipairs(vim.lsp.get_clients()) do
                if not seen[client.name] then
                    seen[client.name] = true
                    items[#items + 1] = client.name
                end
                items[#items + 1] = tostring(client.id)
            end
            table.sort(items)
            return vim.tbl_filter(function(item)
                return item:sub(1, #arglead) == arglead
            end, items)
        end,
    })

    -- LspRestart 停掉了其它 buffer 的 client，而 FileType 不会重复触发，
    -- 所以切回那些 buffer 时按需补挂。只在 LspRestart 用过之后才生效。
    api.nvim_create_autocmd("BufEnter", {
        group = custom_lsp_autocmd,
        callback = function(ev)
            if not m.lsp_needs_reattach then
                return
            end
            local buf = ev.buf
            if api.nvim_buf_get_name(buf) == "" then
                return
            end
            local ft = api.nvim_get_option_value("filetype", { buf = buf })
            if ft == "" then
                return
            end
            -- 用 _enabled_configs 而不是 pairs(vim.lsp.config)：后者只会看到
            -- 已经解析过的配置，而且遍历时会去加载所有 lsp/*.lua。
            for name in pairs(vim.lsp._enabled_configs) do
                if vim.lsp.is_enabled(name) and #vim.lsp.get_clients({ bufnr = buf, name = name }) == 0 then
                    local config = vim.lsp.config[name]
                    if config and (not config.filetypes or vim.tbl_contains(config.filetypes, ft)) then
                        vim.schedule(function()
                            if vim.api.nvim_buf_is_valid(buf)
                                and vim.api.nvim_buf_is_loaded(buf)
                                and #vim.lsp.get_clients({ bufnr = buf, name = name }) == 0
                            then
                                pcall(vim.lsp.start, vim.deepcopy(config), {
                                    bufnr = buf,
                                    _root_markers = config.root_markers,
                                })
                            end
                        end)
                    end
                end
            end
        end,
    })
end

return {
    {
        'neovim/nvim-lspconfig',
        event = "VeryLazy",
        dependencies = {
            'glepnir/lspsaga.nvim',
        },
        config = function()
            local glyphs = require("common").glyphs
            local signs = {
                [vim.diagnostic.severity.ERROR] = { name = "DiagnosticSignError", text = glyphs["sign_error"] },
                [vim.diagnostic.severity.WARN] = { name = "DiagnosticSignWarn", text = glyphs["sign_warn"] },
                [vim.diagnostic.severity.HINT] = { name = "DiagnosticSignHint", text = glyphs["sign_hint"] },
                [vim.diagnostic.severity.INFO] = { name = "DiagnosticSignInfo", text = glyphs["sign_info"] },
            }

            for _, sign in pairs(signs) do
                vim.fn.sign_define(sign.name, { texthl = sign.name, text = sign.text, numhl = "" })
            end

            local config = {
                virtual_text = {
                    prefix = "",
                    spacing = 0,
                    format = function(diagnostic)
                        local sign = signs[diagnostic.severity]
                        if diagnostic.severity == vim.diagnostic.severity.ERROR then
                            return string.format("%s %s", sign.text, diagnostic.message)
                        elseif diagnostic.severity == vim.diagnostic.severity.WARN then
                            return string.format("%s %s", sign.text, diagnostic.message)
                        elseif diagnostic.severity == vim.diagnostic.severity.HINT then
                            return string.format("%s %s", sign.text, diagnostic.message)
                        elseif diagnostic.severity == vim.diagnostic.severity.INFO then
                            return string.format("%s %s", sign.text, diagnostic.message)
                        end
                        return diagnostic.message
                    end
                },
                signs = {
                    severity = vim.diagnostic.severity.ERROR,
                    text = { [vim.diagnostic.severity.ERROR] = glyphs["sign_error"] }
                },
                update_in_insert = false,
                underline = true,
                severity_sort = true,
                float = {
                    border = "rounded"
                }
            }

            vim.diagnostic.config(config)

            set_lsp_autocmd()
            set_lsp()
        end
    },
    {
        'nvimtools/none-ls.nvim',
        event = "VeryLazy",
        config = function()
            local null_ls = require("null-ls")

            null_ls.setup({
                sources = {
                    -- proto
                    null_ls.builtins.formatting.protolint,
                    null_ls.builtins.diagnostics.protolint,

                    -- sql
                    null_ls.builtins.formatting.sql_formatter.with({
                        extra_filetypes = { "mysql" },
                    }),

                    -- shell
                    null_ls.builtins.formatting.shfmt,

                    -- yaml
                    null_ls.builtins.formatting.yamlfmt,

                    -- python
                    null_ls.builtins.formatting.black,
                }
            })
        end
    },
    }
