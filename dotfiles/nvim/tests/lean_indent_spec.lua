-- Tests for config/lean_indent.lua. Run: nvim -l dotfiles/nvim/tests/lean_indent_spec.lua
local here = debug.getinfo(1, 'S').source:sub(2):match('(.*)/tests/')
package.path = here .. '/lua/?.lua;' .. package.path
local lean_indent = require('config.lean_indent')

local failures = 0

-- Re-indents every line top to bottom, as `gg=G` does, and compares the result
-- with `want`. The input is `want` with its indentation stripped or scrambled.
local function check(name, input, want)
  local lines = vim.split(input, '\n')
  for n = 1, #lines do
    local indent = lean_indent.indent(function(i) return lines[i] end, n, 2)
    if indent >= 0 and lines[n]:find('%S') then
      lines[n] = (' '):rep(indent) .. lines[n]:gsub('^%s*', '')
    end
  end
  local got = table.concat(lines, '\n')
  if got ~= want then
    failures = failures + 1
    print(('FAIL %s\n--- got\n%s\n--- want\n%s'):format(name, got, want))
  else
    print('ok   ' .. name)
  end
end

-- Strips all indentation, so the whole layout comes from the module.
local function flat(text)
  return (text:gsub('\n[ \t]+', '\n'))
end

local function case(name, want)
  check(name, flat(want), want)
end

case('term proof with arguments on their own lines', [[
example (p q : Prop) : p ∧ q ↔ q ∧ p :=
  Iff.intro
    (fun h : p ∧ q =>
      And.intro h.right h.left)
    (fun h : q ∧ p =>
      ⟨h.right, h.left⟩)]])

case('nested arguments and closing brackets on their own lines', [[
example (p q r : Prop) : p ∨ (q ∨ r) → (p ∨ q) ∨ r :=
  fun h =>
    h.elim
      (fun hp => Or.inl (Or.inl hp))
      (fun hqr => hqr.elim
        (fun hq => Or.inl (Or.inr hq))
        (fun hr => Or.inr hr)
      )]])

case('have and show stay in line', [[
example (p q r : Prop) : (p → q → r) → p ∧ q → r :=
  fun hpqr hpq =>
    have hqr := hpqr hpq.left
    show r from hqr hpq.right]])

case('statement continues 4 in, proof 2 in', [[
theorem foo (p q : Prop)
    (hp : p) (hq : q) :
    p ∧ q := by
  constructor
  · exact hp
  · exact hq]])

case('declaration by pattern matching', [[
def fib : Nat → Nat
  | 0 => 0
  | 1 => 1
  | n + 2 =>
    fib n + fib (n + 1)]])

case('match arms line up with match', [[
def isZero (n : Nat) : Bool :=
  match n with
  | 0 => true
  | _ => false]])

case('structure fields after where', [[
structure Point where
  x : Nat
  y : Nat
  deriving Repr]])

case('a blank line ends the declaration', [[
open Classical

example (p : Prop) : p ∨ ¬p :=
  em p

-- A comment

theorem t (p : Prop) : p → p :=
  fun hp => hp]])

case('brackets in strings and line comments are ignored', [[
def s : String :=
  "(( ⟨" ++ -- (( [
      "x"]])

-- A block comment's own lines keep their indent; the code after it does not.
check('brackets in block comments are ignored', [[
example : True :=
  /- ( a comment
     spanning lines ( -/
trivial]], [[
example : True :=
  /- ( a comment
     spanning lines ( -/
  trivial]])

case('line continuing an operator', [=[
example (a b : Nat) (h : a = b) : a + b = b + b :=
  have : a + b =
      b + b := by
    rw [h]]=])

case('calc steps', [[
example (a b c : Nat) (h₁ : a = b) (h₂ : b = c) : a = c :=
  calc a = b := h₁
    _ = c := h₂]])

-- Lines inside a block comment keep their indent.
check('block comment keeps its own layout', '/-\n   kept\n -/', '/-\n   kept\n -/')

-- Re-indenting leaves an already well indented `·` alone, even where another
-- level would also do.
check('existing bullet level kept', [[
example (p : Prop) (hp : p) : p ∧ p ∧ p := by
  constructor
  · exact hp
  · constructor
    · exact hp
  · exact hp]], [[
example (p : Prop) (hp : p) : p ∧ p ∧ p := by
  constructor
  · exact hp
  · constructor
    · exact hp
  · exact hp]])

if failures > 0 then
  print(failures .. ' failed')
  os.exit(1)
end
print('all passed')
