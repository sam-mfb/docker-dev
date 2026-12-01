-- Indentation for Lean 4, used in place of lean.nvim's (after/indent/lean.lua
-- installs it). Lean has no formatter, so this only decides how far each line
-- is indented, from the lines above it, in the style of Lean's core library
-- and Mathlib:
--
--   * A declaration's statement continues 4 spaces in; its proof starts 2 in.
--   * The body after `:=`, `=>`, `by`, `fun`, `from`, `then`, ... is one
--     step (2 spaces) further in.
--   * Arguments placed on their own lines are one step past the function.
--   * A line inside an unclosed bracket is one step past the line that opened
--     it. A line starting with a closing bracket lines up with that line.
--   * A line continuing an expression (after `∧`, `+`, `→`, ...) is 4 in.
--   * Once a multi-line argument closes, the next line returns to its indent.
--   * `|` and `·` lines line up with the earlier ones they follow.
--
-- It cannot move text between lines, such as joining a `)` on a line of its
-- own onto the line above.
local M = {}

local PAIRS = { ['('] = ')', ['['] = ']', ['{'] = '}', ['⟨'] = '⟩', ['⦃'] = '⦄', ['⟦'] = '⟧' }
local CLOSERS = {}
for open, close in pairs(PAIRS) do CLOSERS[close] = open end

local function set(words)
  local s = {}
  for _, w in ipairs(words) do s[w] = true end
  return s
end

-- Declarations: their statement is followed by `:=`, `where` or `|` cases.
local DECLS = set({
  'theorem', 'lemma', 'def', 'example', 'instance', 'abbrev', 'axiom', 'opaque',
  'structure', 'class', 'inductive',
})
-- Words that may come before a declaration's keyword.
local MODIFIERS = set({
  'private', 'protected', 'noncomputable', 'partial', 'unsafe', 'nonrec', 'scoped', 'local',
})
-- Commands that always start at column 0.
local COMMANDS = set({
  'namespace', 'section', 'end', 'open', 'variable', 'universe', 'set_option', 'import',
  'attribute', 'macro', 'macro_rules', 'syntax', 'elab', 'notation', 'infix', 'infixl',
  'infixr', 'prefix', 'postfix', 'mutual', 'initialize',
})
-- Line endings after which the next line is one step further in.
local BLOCK_SYMBOLS = { ':=', '=>', '↦' }
local BLOCK_WORDS = { 'by', 'do', 'then', 'else', 'from', 'where', 'with', 'fun', 'try', 'finally', 'calc' }
-- Line endings that leave an expression unfinished: the next line continues it.
local CONTINUATIONS = {
  '→', '->', '↔', '∧', '∨', '∘', '×', '=', '≠', '≤', '≥', '<', '>', '+', '-', '*', '/', '^',
  '++', '::', '<|', '$', '|>', '∣', '∈', '∉', '⊆', '∪', '∩', '•', '≃', '&&', '||', '>>=',
}

local function char_len(byte)
  if byte < 0xC0 then return 1 elseif byte < 0xE0 then return 2 elseif byte < 0xF0 then return 3 end
  return 4
end

-- Whether a byte can end a Lean identifier (non-ASCII bytes count, so `hα`
-- and `x₁` are identifiers).
local function ident_byte(byte)
  return byte ~= nil and (byte >= 0x80 or string.char(byte):find("[%w_.'!?]") ~= nil)
end

local function ends_with(code, suffix)
  return #code >= #suffix and code:sub(-#suffix) == suffix
end

local function ends_word(code, word)
  return ends_with(code, word) and not ident_byte(code:byte(#code - #word))
end

local function ends_block(code)
  for _, s in ipairs(BLOCK_SYMBOLS) do
    if ends_with(code, s) then return true end
  end
  for _, w in ipairs(BLOCK_WORDS) do
    if ends_word(code, w) then return true end
  end
  return false
end

local function ends_colon(code)
  return ends_with(code, ':') and not ends_with(code, '::')
end

local function ends_continuation(code)
  if ends_block(code) then return false end
  for _, s in ipairs(CONTINUATIONS) do
    if ends_with(code, s) then return true end
  end
  return false
end

local function first_word(code)
  return code:match("^[%a_][%w_.'!?]*") or ''
end

-- The keyword of a declaration line, after any `@[...]` and modifiers.
local function decl_keyword(code)
  code = code:gsub('^@%b[]%s*', '')
  local word = first_word(code)
  while MODIFIERS[word] do
    code = code:sub(#word + 1):gsub('^%s*', '')
    word = first_word(code)
  end
  return word
end

local function is_decl(code)
  return DECLS[decl_keyword(code)] == true
end

local function is_command(code)
  local word = decl_keyword(code)
  return DECLS[word] or COMMANDS[word] or code:find('^#') ~= nil or code:find('^@%[') ~= nil
end

local function indent_of(text)
  -- Lean rejects tabs, so each leading space or tab counts as one column.
  return #text:match('^[ \t]*')
end

local function starts_with(code, prefix)
  return code:sub(1, #prefix) == prefix
end

-- The first character of the code, or ''.
local function first_char(code)
  local byte = code:byte(1)
  return byte and code:sub(1, char_len(byte)) or ''
end

-- Reads one line, updating `state` (open brackets, block comment depth,
-- whether inside a string). Returns what the rules need to know about it.
local function scan(state, text, lnum)
  local stack = state.stack
  local info = {
    lnum = lnum,
    indent = indent_of(text),
    starts_hidden = state.comment > 0 or state.string, -- starts in a comment or string
    depth_before = #stack,
    assigns = false, -- has `:=` outside brackets
  }
  local low = #stack
  local code = {}
  local i, n = 1, #text
  while i <= n do
    local byte = text:byte(i)
    local len = char_len(byte)
    local ch = text:sub(i, i + len - 1)
    local two = text:sub(i, i + 1)
    if state.comment > 0 then
      if two == '/-' then
        state.comment = state.comment + 1
        i = i + 2
      elseif two == '-/' then
        state.comment = state.comment - 1
        i = i + 2
      else
        i = i + len
      end
    elseif state.string then
      if ch == '\\' then
        i = i + 1
        local nb = text:byte(i)
        i = i + (nb and char_len(nb) or 0)
      else
        if ch == '"' then
          state.string = false
          code[#code + 1] = '"'
        end
        i = i + len
      end
    elseif two == '--' then
      break
    elseif two == '/-' then
      state.comment = 1
      i = i + 2
    elseif ch == '"' then
      state.string = true
      code[#code + 1] = '"'
      i = i + 1
    elseif ch == "'" and not ident_byte(text:byte(i - 1))
        and (text:find("'", i + 1, true) or math.huge) - i <= 5 then
      -- A character literal such as '(' or '\n'.
      code[#code + 1] = "' '"
      i = text:find("'", i + 1, true) + 1
    else
      if PAIRS[ch] then
        stack[#stack + 1] = { lnum = lnum }
      elseif CLOSERS[ch] then
        local top = table.remove(stack)
        if top and #stack < low then
          low = #stack
          info.outer_open = top.lnum -- outermost bracket from earlier lines closed here
        end
      elseif two == ':=' and #stack == 0 then
        info.assigns = true
      end
      code[#code + 1] = ch
      i = i + len
    end
  end
  info.code = table.concat(code):match('^%s*(.-)%s*$')
  return info
end

-- The nearest line above `lnum` that starts a command at column 0. Brackets
-- are assumed balanced there, so scanning starts from it.
local function scan_start(get_line, lnum)
  for l = lnum - 1, 1, -1 do
    local text = get_line(l)
    if text:find('^%S') and is_command(text) then return l end
  end
  return 1
end

---The indent for line `lnum`, or -1 to keep its current indent.
---@param get_line fun(lnum: integer): string returns a line of the buffer
---@param lnum integer the line to indent (1-based)
---@param sw integer the indent step (shiftwidth)
---@return integer
function M.indent(get_line, lnum, sw)
  if lnum <= 1 then return 0 end
  local start = scan_start(get_line, lnum)

  local state = { stack = {}, comment = 0, string = false }
  local infos, prev_code = {}, {}
  local last, blank_after_last = nil, false
  local first_assign -- first line where the declaration's statement ends
  for l = start, lnum - 1 do
    local text = get_line(l)
    local info = scan(state, text, l)
    infos[l] = info
    if info.code ~= '' then
      prev_code[l] = last
      last, blank_after_last = l, false
      local ends_statement = info.assigns
        or (info.depth_before == 0 and starts_with(info.code, '|'))
        or (#state.stack == 0 and ends_word(info.code, 'where'))
      if ends_statement and not first_assign then first_assign = l end
    elseif text:find('^%s*$') then
      blank_after_last = true
    end
  end

  if state.comment > 0 or state.string then return -1 end

  local current = get_line(lnum)
  local cur = current:match('^%s*(.-)%s*$')
  local stack = state.stack
  if #stack == 0 and is_command(cur) then return 0 end
  if not last or (#stack == 0 and blank_after_last) then return 0 end

  -- Where the expression that the previous line ends began: back past any
  -- brackets it closes, and past lines it continues.
  local function logical_start(l)
    while true do
      local info = infos[l]
      local before = prev_code[l]
      if info.outer_open then
        l = info.outer_open
      elseif before and (ends_continuation(infos[before].code) or ends_colon(infos[before].code)) then
        l = before
      else
        return l
      end
    end
  end

  local prev = infos[last]
  local s = infos[logical_start(last)]
  local base = s.indent
  local inner = base + (starts_with(s.code, '·') and 2 or 0) -- where a `·` item's text starts
  local decl = is_decl(infos[start].code) and infos[start] or nil
  local first = first_char(cur)

  -- A closing bracket lines up with the line that opened it.
  if CLOSERS[first] and #stack > 0 then
    return infos[stack[#stack].lnum].indent
  end

  if decl and not first_assign then
    -- Still in the declaration's statement, or starting its `|` cases.
    return decl.indent + ((first == '|' and #stack == 0) and sw or 2 * sw)
  end
  if decl and first_assign == last and (ends_with(prev.code, ':=') or ends_word(prev.code, 'by')
      or ends_word(prev.code, 'where')) then
    -- The proof or body of the declaration.
    return decl.indent + sw
  end

  -- `|` and `·` items line up with earlier items at the same level.
  local marker = (first == '|' or first == '·') and first or nil
  if marker == '|' and ends_word(prev.code, 'with') then return base end
  if marker then
    -- The level of a new list under the previous line counts too.
    local candidates, lowest = { inner }, math.huge
    local l = last
    while l do
      local info = infos[l]
      if starts_with(info.code, marker) and info.indent <= lowest then
        candidates[#candidates + 1] = info.indent
      end
      lowest = math.min(lowest, info.indent)
      l = prev_code[l]
    end
    if #candidates > 1 then
      local mine, best = indent_of(current), candidates[1]
      for _, c in ipairs(candidates) do
        if c == mine then return c end
        if math.abs(c - mine) < math.abs(best - mine) then best = c end
      end
      return best
    end
    if marker == '|' and decl and not first_assign then return decl.indent + sw end
  end

  if ends_block(prev.code) then return inner + sw end
  if ends_colon(prev.code) then return inner + 2 * sw end
  if ends_continuation(prev.code) then return inner + 2 * sw end

  -- Inside a bracket opened by the previous expression.
  if #stack > 0 and stack[#stack].lnum >= s.lnum then return inner + sw end

  -- An argument on its own line, after the function it is passed to.
  local s_text = s.code:gsub('^·%s*', '')
  local s_is_argument = PAIRS[first_char(s_text)] or first_word(s_text) == 'fun'
  if PAIRS[first] and not s_is_argument then return inner + sw end

  -- The next step of a `calc`.
  if first == '_' and first_word(s_text) == 'calc' then return inner + sw end

  return inner
end

---For 'indentexpr': the indent of line v:lnum in the current buffer.
function M.indentexpr()
  local function get_line(l)
    return vim.api.nvim_buf_get_lines(0, l - 1, l, true)[1]
  end
  return M.indent(get_line, vim.v.lnum, vim.fn.shiftwidth())
end

return M
