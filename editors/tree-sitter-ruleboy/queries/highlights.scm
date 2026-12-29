; Ruleboy highlights, using Helix scope names.
;
; Editors disagree about which pattern wins when two match the same node
; (older Helix: the first; Neovim, newer Helix and the tree-sitter CLI:
; the last). So no two patterns here match the same node, and the order
; does not matter. Keep it that way: when a pattern needs a special case,
; use #any-of? for the case and #not-any-of? for the rest.

(comment) @comment
(string) @string
(char) @constant.character
(note_name) @string
(int) @constant.numeric.integer
(boolean) @constant.builtin.boolean
(body "true" @constant.builtin.boolean)

(var) @variable
(wildcard) @variable.builtin

; Phases and rule names

(phases_decl (name) @namespace)
(phase_block name: (name) @namespace)
(rule name: (name) @label)

; Fact types: declared, matched, cleared or placed by a grid

(fact_decl name: (name) @type)
(flags (name) @type)
(pattern name: (name) @type)
(clear_head (name) @type)
(legend (name) @type)
(enum_decl name: (name) @type)
(type_name) @type
(primitive_type) @type.builtin

; Body items: built-in actions, or insertions of facts

(item "sound" @function.builtin)
((item name: (name) @function.builtin)
  (#any-of? @function.builtin
    "draw" "fill" "erase" "rect" "line" "pixel" "circle" "disc"
    "text" "number" "restart" "invert" "song"))
((item name: (name) @type)
  (#not-any-of? @type
    "draw" "fill" "erase" "rect" "line" "pixel" "circle" "disc"
    "text" "number" "restart" "invert" "song"))

; Calls in conditions: built-in functions, or queries of facts

((call name: (name) @function.builtin)
  (#any-of? @function.builtin
    "abs" "min" "max" "random" "every" "width" "height" "onscreen" "offscreen"
    "touches" "dx" "dy" "angle" "distance" "manhattan"))
((call name: (name) @type)
  (#not-any-of? @type
    "abs" "min" "max" "random" "every" "width" "height" "onscreen" "offscreen"
    "touches" "dx" "dy" "angle" "distance" "manhattan"))

; Bare names used as values: built-in values, or constants, enum values,
; sprites and sounds

((symbol) @variable.builtin
  (#any-of? @variable.builtin "frame" "width" "height" "max_x" "max_y"))
((symbol) @constant
  (#not-any-of? @constant "frame" "width" "height" "max_x" "max_y"))

; Declared names

(field_decl name: (name) @variable.other.member)
(key (name) @variable.other.member)
(enum_decl value: (name) @type.enum.variant)
(const_decl name: (name) @constant)
(sprite_decl name: (name) @constant)
(sound_decl name: (name) @constant)

; Keywords. `sprite` and `sound` are also types and `sound` an action,
; so they are matched only where they start a declaration.

[
  "const" "enum" "state" "art" "fps" "phases"
  "cap" "key" "all" "grid" "list"
] @keyword
(sprite_decl "sprite" @keyword)
(sound_decl "sound" @keyword)

["not" "or" "count"] @keyword.operator
(head removed: "-" @keyword.operator)
(clear_head "-" @keyword.operator)

; Operators. `-` also marks a removed head, so it is matched by parent.

["=>" "|" "@" "->" ".." "="] @operator
(binary ["==" "!=" "<" "<=" ">" ">=" "+" "-" "*" "/" "%"] @operator)
(unary "-" @operator)
(negative "-" @operator)
(bound "-" @operator)

["(" ")" "[" "]" "{" "}"] @punctuation.bracket
["," "." ":"] @punctuation.delimiter
