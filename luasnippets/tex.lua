-- Personal LaTeX snippets (on top of luasnip-latex-snippets + friendly-snippets).
-- Returns { regular snippets }, { autosnippets }.
local ls = require("luasnip")
local s, t, i, f, d, sn = ls.snippet, ls.text_node, ls.insert_node, ls.function_node, ls.dynamic_node, ls.snippet_node
local fmta = require("luasnip.extras.fmt").fmta
local rep = require("luasnip.extras").rep

local function math() return vim.fn["vimtex#syntax#in_mathzone"]() == 1 end
local function text() return not math() end
-- in math, and the trigger isn't the tail of a hand-typed \command
local function math_nobs(line_to_cursor, trigger)
  return math() and line_to_cursor:sub(-#trigger - 1, -#trigger - 1) ~= "\\"
end
local function line_begin(line_to_cursor, matched_trigger)
  return line_to_cursor:sub(1, -(#matched_trigger + 1)):match("^%s*$") ~= nil
end
local function visual(_, parent) return sn(nil, i(1, parent.snippet.env.LS_SELECT_DEDENT)) end

local snippets = {
  s({ trig = "beg", dscr = "begin/end environment" },
    fmta("\\begin{<>}\n\t<>\n\\end{<>}", { i(1), i(0), rep(1) })),
  s({ trig = "fig", dscr = "figure" }, fmta([[
\begin{figure}[htbp]
	\centering
	\includegraphics[width=<>\linewidth]{<>}
	\caption{<>}
	\label{fig:<>}
\end{figure}]], { i(1, "0.8"), i(2), i(3), i(4) })),
  s({ trig = "tab", dscr = "table" }, fmta([[
\begin{table}[htbp]
	\centering
	\caption{<>}
	\label{tab:<>}
	\begin{tabular}{<>}
		\toprule
		<>
		\bottomrule
	\end{tabular}
\end{table}]], { i(1), i(2), i(3, "lcr"), i(0) })),
  s({ trig = "item", dscr = "itemize" }, fmta("\\begin{itemize}\n\t\\item <>\n\\end{itemize}", { i(0) })),
  s({ trig = "enum", dscr = "enumerate" }, fmta("\\begin{enumerate}\n\t\\item <>\n\\end{enumerate}", { i(0) })),
  s({ trig = "sec", dscr = "section" }, fmta("\\section{<>}\n\\label{sec:<>}\n\n<>", { i(1), i(2), i(0) })),
  s({ trig = "ssec", dscr = "subsection" }, fmta("\\subsection{<>}\n\\label{sec:<>}\n\n<>", { i(1), i(2), i(0) })),
  s({ trig = "thm", dscr = "theorem" }, fmta("\\begin{theorem}\n\t<>\n\\end{theorem}", { i(0) })),
  s({ trig = "prf", dscr = "proof" }, fmta("\\begin{proof}\n\t<>\n\\end{proof}", { i(0) })),
  s({ trig = "ali", dscr = "align*" }, fmta("\\begin{align*}\n\t<>\n\\end{align*}", { i(0) })),
  s({ trig = "eq", dscr = "equation" }, fmta("\\begin{equation}\n\t<>\n\t\\label{eq:<>}\n\\end{equation}", { i(1), i(2) })),
}

local autosnippets = {
  -- Text-mode wrappers (use with visual selection: select, <Tab>, type trigger)
  s({ trig = "tii", snippetType = "autosnippet", dscr = "italic" },
    fmta("\\textit{<>}", { d(1, visual) }), { condition = text }),
  s({ trig = "tbb", snippetType = "autosnippet", dscr = "bold" },
    fmta("\\textbf{<>}", { d(1, visual) }), { condition = text }),
  -- Math-mode helpers (wordTrig + no-backslash guard so typing \\mathbb etc. by hand is never touched)
  s({ trig = "bb", snippetType = "autosnippet" }, fmta("\\mathbb{<>}", { i(1) }), { condition = math_nobs }),
  s({ trig = "pd", snippetType = "autosnippet", dscr = "partial derivative" },
    fmta("\\frac{\\partial <>}{\\partial <>}", { i(1), i(2) }), { condition = math_nobs }),
}

return snippets, autosnippets
