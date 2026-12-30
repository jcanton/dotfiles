-- Whether the file's repo formats Markdown with mdformat in pre-commit
local function uses_mdformat(buf)
    -- Dotfiles are opened through their links in $HOME
    local path = vim.uv.fs_realpath(vim.api.nvim_buf_get_name(buf))
    local root = path and vim.fs.root(path, ".pre-commit-config.yaml")
    if not root then
        return false
    end
    local config = vim.fn.readfile(root .. "/.pre-commit-config.yaml")
    return vim.iter(config):any(function(line)
        return line:find("^%s*%-%s*id:%s*mdformat%s*$") ~= nil
    end)
end

return {
    "stevearc/conform.nvim",
    opts = function(_, opts)
        local formatters = opts.formatters_by_ft.markdown
        opts.formatters_by_ft.markdown = function(buf)
            -- "never" because the oxfmt language server also formats Markdown
            return uses_mdformat(buf) and { lsp_format = "never" } or formatters
        end
    end,
}
