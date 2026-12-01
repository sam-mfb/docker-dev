-- Lean indentation from config/lean_indent.lua, replacing lean.nvim's. This
-- runs after lean.nvim's indent/lean.lua, so its settings win.
vim.bo.indentexpr = "v:lua.require'config.lean_indent'.indentexpr()"
-- Re-indent a line when it starts with a bracket or `|`, and on new lines.
-- Not on `:` or `else`, which Vim's defaults include.
vim.bo.indentkeys = '0(,0[,0{,0=⟨,0=⦃,0=⟦,0),0],0},0=⟩,0=⦄,0=⟧,0=|,!^F,o,O'
vim.bo.smartindent = false

vim.b.undo_indent = 'setlocal indentexpr< indentkeys< smartindent<'
