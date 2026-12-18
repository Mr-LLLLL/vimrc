-- 最近一次 Telescope 结果直接跳转的位置，供 lualine 组件显示（如 3/10）
local M = {
    index = 0,
    total = 0,
}

function M.set(index, total)
    M.index = index or 0
    M.total = total or 0
end

function M.clear()
    M.index = 0
    M.total = 0
end

function M.format()
    if M.total > 0 and M.index > 0 then
        return string.format("[%d/%d]", M.index, M.total)
    end
    return ""
end

return M
