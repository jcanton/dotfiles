return {
    "okuuva/auto-save.nvim",
    lazy = false,
    init = function()
        -- Format only on a manual save, not when leaving the buffer or window
        local group = vim.api.nvim_create_augroup("auto_save_no_format", { clear = true })
        local previous
        vim.api.nvim_create_autocmd("User", {
            group = group,
            pattern = "AutoSaveWritePre",
            callback = function(args)
                local b = vim.b[args.data.saved_buffer]
                previous = b.autoformat
                b.autoformat = false
            end,
        })
        vim.api.nvim_create_autocmd("User", {
            group = group,
            pattern = "AutoSaveWritePost",
            callback = function(args)
                vim.b[args.data.saved_buffer].autoformat = previous
            end,
        })
    end,
    opts = {
        trigger_events = { -- See :h events
            immediate_save = { "BufLeave", "FocusLost", "QuitPre", "VimSuspend" }, -- vim events that trigger an immediate save
            defer_save = {}, -- vim events that trigger a deferred save (saves after `debounce_delay`)
            cancel_deferred_save = { "InsertEnter" }, -- vim events that cancel a pending deferred save
        },
        debounce_delay = 1000, -- delay after which a pending save is executed
    },
    keys = {
        { "<leader>uv", "<cmd>ASToggle<CR>", desc = "Toggle autosave" },
    },
}
