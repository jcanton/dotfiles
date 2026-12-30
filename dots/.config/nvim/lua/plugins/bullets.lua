return {
    "bullets-vim/bullets.vim",
    ft = "markdown",
    init = function()
        -- The defaults also take <leader>x, >> and <c-t>, see keys below
        vim.g.bullets_set_mappings = 0
        -- Markdown has no "a." or "iv." lists
        vim.g.bullets_max_alpha_characters = 0
        vim.g.bullets_enable_roman_list = 0
        -- Would nest the item after "- foo:" and change its marker to "*"
        vim.g.bullets_auto_indent_after_colon = 0
    end,
    keys = {
        { "o", "<Plug>(bullets-newline)", ft = "markdown", desc = "New line or list item" },
        {
            "<cr>",
            function()
                -- bullets only acts at the end of the line, elsewhere mini.pairs splits foo(|)
                if vim.fn.col(".") == vim.fn.col("$") then
                    return vim.keycode("<Plug>(bullets-newline)")
                end
                return MiniPairs.cr()
            end,
            mode = "i",
            ft = "markdown",
            expr = true,
            replace_keycodes = false,
            desc = "New line or list item",
        },
    },
}
