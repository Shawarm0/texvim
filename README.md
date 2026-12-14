# texvim: an Overleaf-style LaTeX editor in Neovim

`texvim` is a separate Neovim config (`NVIM_APPNAME=nvim-latex`). It shares nothing with `~/.config/nvim`.
It works on macOS, Linux and Windows, and everything it needs comes with it, the PDF viewer included.

## Install

### Windows: the installer

Download `texvim-setup.exe` from the repository's **Releases** page and run it. No administrator rights are needed. It installs texvim as an app of its own:
- **Its own window:** a Start-menu entry and icon, opening a terminal that runs only texvim (WezTerm, set up for it, with the fonts and icons built in).
- **Included:** Neovim, git (for the plugins) and chafa (template previews) come inside the installer. A Neovim you installed yourself is not touched.
- **LaTeX:** setup looks for TeX Live or MiKTeX. If neither is there, it offers to install TeX Live: the recommended set (about 4 GB, everything the templates use) or all of it.
- **Options:** double-clicking a `.tex` file opens it in texvim, and a `texvim` command for PowerShell.
- **Updating:** texvim checks for a new release once a day and tells you when there is one. `:TexUpdate` then downloads it, saves your files, closes texvim, updates it and opens it again. Your settings, plugins and highlights are kept. Running a newer `texvim-setup.exe` by hand does the same. (The check needs the GitHub repository to be public.)
- **Search:** ripgrep and fd come with it, for finding files and grep.
- **TeX Live later:** run setup again.
- **Uninstalling:** Settings → Apps. Your settings and highlights in `%LOCALAPPDATA%\texvim-data` are kept.

Building it: the GitHub workflow in `.github/workflows/windows.yml` builds the installer on Windows from `installer/`, then installs, uses and uninstalls it on a clean machine. Run it from the Actions tab, or push a tag (`git tag v1.0.0 && git push --tags`) to also publish a release.

### Any system: from the repository

You need three things that texvim can't bundle:
- **Neovim 0.11 or newer:** `brew install neovim`, `winget install Neovim.Neovim`, or the [release page](https://github.com/neovim/neovim/releases) on Linux (distribution packages are often too old).
- **git**, to download the plugins on first start.
- **A TeX distribution:** MacTeX on macOS, TeX Live on Linux (`sudo apt install texlive-full`, or the [TeX Live installer](https://tug.org/texlive/)), TeX Live or MiKTeX on Windows. With MiKTeX also install Strawberry Perl, which `latexmk` needs.

A [Nerd Font](https://www.nerdfonts.com/) in your terminal makes the icons show.

Then put this folder anywhere and start it with the launcher inside:
- **macOS / Linux:** `nvim-latex/bin/texvim` (add `nvim-latex/bin` to your PATH to type just `texvim`).
- **Windows:** `nvim-latex\bin\texvim.cmd`, from PowerShell, cmd or a shortcut. Add `nvim-latex\bin` to your PATH to type just `texvim`.

The first start downloads the plugins and language servers, which takes about a minute.
`:checkhealth texvim` then lists what was found and what's missing on that machine.

Optional extras:
- `rg` and `fd` make file search faster.
- A C compiler (on Windows, `winget install zig.zig`) adds tree-sitter highlighting for Markdown and Lua.
- `chafa` draws template previews in terminals that can't show images.

| Command | What it does |
|---|---|
| `texvim` | Open the dashboard |
| `texvim paper.tex` | Open or create a document |
| `texconfig` | Edit this config |

Leader key = **Space**. Press Space and wait to see every command. LaTeX commands are under **Space l**.

## The workflow

1. **Open the document.** Run `texvim main.tex`, or start a new project from a template (below).
   Compiling starts automatically, and the first build opens the PDF in **TexView** (below).
2. **Write.** About 1 second after you stop typing, the file saves itself and recompiles.
   The PDF updates in place with no flash, keeping your scroll position and zoom.
   If the line you're editing is off-screen, the PDF scrolls to it.
3. **Errors** show inline on the line that caused them, with a red underline and a message.
   They also appear in the status bar (✓ PDF up to date / ✗ 2 errors).
   - Nothing pops up.
   - The PDF still updates.
   - `]d` / `[d` jump between errors. `Space l e` opens the full error and warning list.
4. **PDF to source:** double-click anywhere in the PDF. Neovim jumps to that line and comes to the front.
   **Source to PDF:** `Space l v` scrolls the PDF to the cursor's line and highlights it.

Choose the engine with the first line of the main file. pdfLaTeX is the default.
```
%! TeX program = lualatex     % or xelatex / pdflatex
```
If you change it while the editor is open, press `Space l k` then `Space l l` to restart the compiler.

## The PDF viewer (TexView)

TexView is the PDF viewer built into this config. It works like Preview, plus the LaTeX parts:
reloads never flicker, double-click jumps to the source, and your highlights survive recompiles.
It comes in two forms, with the same keys and features:
- **macOS:** a native app (Swift, in `viewer/`). Everything below describes this one.
- **Windows and Linux:** TexView Web (see [below](#texview-web-windows-and-linux)).

- It builds itself the first time you open a `.tex` file, which takes a few seconds. That needs only the Xcode command line tools, which are already installed.
- It lives in `~/.local/share/nvim-latex/texview/`.
- It never takes keyboard focus while you're typing.
- After editing anything in `viewer/`, run `:TexViewBuild` (or just open a `.tex` file: it rebuilds when the source is newer).
- `?` (or Help → TexView Shortcuts) lists every key.

**Text.** Drag to select text, then ⌘C to copy. Lines in a paragraph are joined, and words hyphenated across lines are put back together, so pasted text reads normally (⌥⌘C keeps the PDF's line breaks).
pdfLaTeX doesn't store the spaces between words, so TexView works them out when it opens the PDF. This needs a PDF compiled with the `latexmkrc` here; with others, some fonts may copy without spaces.

**Highlights.** Select text and press `h`, or right-click → Highlight to pick a colour.
- They're stored in `~/Library/Application Support/TexView`, never in your project or the PDF.
- After a recompile, each highlight finds its text again, even if it moved to another line or page. If you rewrote that text, it's shown dashed in red at its old place.
- The sidebar's Highlights tab lists them; click one to jump to it.
- File → Export with Highlights saves a copy with real PDF highlight annotations, for Preview, Acrobat or sending to someone. Print includes them too.

**Sidebar** (`s`): Contents (your `\section`s; click to jump), Pages (thumbnails), Highlights.

| In TexView | Action |
|---|---|
| **Double-click** (or ⌘-click) | Jump to that line in Neovim |
| Drag · Shift-click · ⌥ double/triple-click | Select text · extend the selection · select a word / line |
| ⌘C or `y` · ⌘A | Copy · select all |
| `h` · right-click | Highlight (last colour) · copy, highlight, look up, find, copy page as image |
| ⌘F or `/` · Enter / `n` `N` · ⌘E | Search (every match is marked) · next / previous match · search for the selection |
| Click a link | Follow a `\ref`, `\cite` or URL; ⌘[ / ⌘] (or Ctrl-O / Ctrl-I) go back / forward |
| `j` `k` · Space `d` `u` · ← → | Scroll a line · scroll a screen · previous / next page |
| `g` `G` · `12G` · ⌥⌘G | First / last page · page 12 · go to page… |
| `+` `-` · `0` or `w` · `f` · ⌘1 | Zoom · fit width (the default) · fit page · actual size |
| `t` · `i` · `s` | Two pages side by side · dark pages · sidebar |
| `p` | Present: full screen, one page at a time (arrows/click to move, `b` black screen, Esc to leave) |
| Esc | Clear the selection, then the search |
| ⌘O · ⌘P · ⇧⌘R | Open in Preview · print · show in Finder |
| ⌘W | Close. Recompiles won't reopen it; `Space l v` does |

Each PDF remembers its page, zoom and layout.

### TexView Web (Windows and Linux)

On Windows and Linux, Neovim runs the viewer itself. A tiny web server inside Neovim (`lua/texvim/web.lua`, listening only on 127.0.0.1) shows the PDF in a browser window, using Mozilla's PDF.js. PDF.js is bundled in `viewer/web/pdfjs`, so there's nothing to install.
- If Chrome, Edge or Chromium is installed, the PDF opens as an app window without tabs or an address bar. Edge is always there on Windows. Otherwise it opens in your default browser.
- **Same as the macOS app:**
  - flicker-free reload: the new PDF is drawn behind the old one and swapped in once it's finished
  - double-click to jump to the source; `Space l v` to show the cursor's line
  - drag-select and copy with paragraphs joined
  - highlights that follow their text across recompiles
  - search, contents, page thumbnails, dark pages, two-up, presentation, back/forward
  - the same keys (`?` lists them)
- **Differences:**
  - To print or save, Ctrl+P opens the plain PDF in the browser.
  - There's no Export with Highlights.
- After a double-click, texvim tries to bring the terminal back to the front. On Windows that uses the window title ("texvim - file.tex"); on Linux, `xdotool` or `wmctrl` if one is installed. Otherwise switch back with Alt-Tab.
- A viewer window left open reconnects by itself when you open the document again.
- To use the web viewer on macOS as well, add `vim.g.texvim_viewer = "web"` at the top of `init.lua`. `vim.g.texview_browser = "/path/to/browser"` picks the browser.

## Opening a project

Press `p` on the start screen, or `Space f p` at any time, and type part of the project's name. The list has every folder with `.tex` files in your projects folder, those directly in your home folder, and wherever you recently edited one. Enter makes that folder the working folder and opens `main.tex` (or the only document in it; if there are several, the file tree opens so you can choose). For a folder that isn't listed, press `Ctrl-O` there to browse the whole computer.

## Templates

Start a new project with any of these:
- `Space l n`
- `:TexNew`
- `n` on the dashboard

First choose a category (the right-hand side lists what's in it), then a template. You can also type a
template's name straight away. As you move through the templates, the right-hand side shows a
sample page of the highlighted template. In iTerm2 it is a sharp image (iTerm2's inline-image
protocol); kitty, Ghostty and WezTerm also show the real page. Other terminals get a coloured-block
version drawn by TexView. On Windows and Linux the picture is each template's `preview.png`: as an image in kitty, Ghostty or WezTerm, as text art with `chafa`, otherwise the source.

| Key in the picker | Action |
|---|---|
| **Enter** | Choose the template, then name the project folder |
| **Backspace** | Back to the categories |
| **Ctrl-S** | Switch the preview between the sample page and the template's `main.tex` |
| **Ctrl-O** | Open the full sample PDF in TexView |

Shortcut: `:TexNew resume my-cv` creates a project directly.

New projects go in your projects folder, `Documents/LaTeX` unless you change it. The folder name you type is created inside it; a full path (`C:\Work\paper`, `~/papers/x`) is used as it is. The first time, texvim asks for your name, which goes into new documents (author, signature, CV header).

| Command | What it does |
|---|---|
| `:TexProjectsFolder` | Show or change the folder new projects go in |
| `:TexAuthor` | Show or change your name for new documents |

Both are kept in `texvim-settings.json` in Neovim's data folder, so updates don't reset them. The Windows app also opens in the projects folder.

**Lecture notes**

| Template | What you get |
|---|---|
| `notes` | Lecture notes: coloured boxes for definitions, theorems, examples and remarks, contents, TikZ figure |
| `cornell` | Cornell notes: `\cue{question}{notes}` puts the question on the left and the notes on the right; dark summary box at the end |
| `slide-notes` | Slides beside your explanation: save the lecture as `figs/slides.pdf`, then `\slide{page}{notes}` |
| `code-notes` | Programming and algorithms: highlighted code, pseudocode, array traces, complexity table, IBM Plex |
| `margin-notes` | Notes with a wide margin for key words (`\keyword`), questions (`\ask`) and reminders (`\remind`) |
| `handout` | Tufte-style handout: wide margin with side notes and a margin figure, Palatino |

**Study & revision**

| Template | What you get |
|---|---|
| `textbook` | A study book that explains each lecture in depth, with numbered definitions and examples, code and diagrams explained step by step, and questions. Laid out for distributed systems. See below |
| `problem-book` | A revision book in which each idea starts with what goes wrong without it, with practice, solutions and a mock paper. Laid out for distributed systems. See below |
| `study-book` | A book for revising a whole module, one in-depth chapter per lecture. See below |
| `topic-sheet` | One topic on one page: facts, formulas, picture, worked example, mistakes, self-test |
| `flashcards` | Eight cards per A4 page from `\card{topic}{question}{answer}`; print double-sided and cut |
| `cheatsheet` | One-page landscape cheat sheet: three columns of coloured topic boxes, Roboto Condensed |

The textbook (`textbook`) is for writing up lectures in full, one chapter per topic. The pages are white and quiet, with headings in the book font, small labels in the code font and dark code blocks. Green marks the structure, and amber marks what needs care: common mistakes, lost messages, parts still to write.
- **What's in it:** six chapters on distributed systems. Remote calls, time and order, and locking and commitment are written out. Total order, transactions and system design have their headings, and `\todo` notes where your lecture notes go.
- **Explain:** `\intro`, `\keyidea{...}` in large type, numbered `definition` and `example` boxes, `\note`, `\mistake`, `\examtip`, and `\lecture{Lecture 3, slides 4--20}` to say where a section comes from.
- **Code in steps:** write `<1>`, `<2>` at the end of a line in a `code` block, and explain them in a `steps` list below it.
- **Diagrams in plain words:** `\diagram{\spacetime[clocks=lamport]{P, Q}{P sends m1, Q gets m1}}{Caption}` draws the diagram and works out the clocks. `\schedule` and `\precedence` work as in the problem book below.
- **Questions:** `\question ... \answer ...` in a `practice` block, or `\part[3]` with marks in an `exam` block. Answers are printed at the back; click a number to jump between the two.
- **At the back:** `\revisionpages` prints every key idea and chapter summary on a few pages, `\definitions` lists the definitions, `\solutions` the answers.
- **Make it yours:** `\usepackage[amber]{textbook}` makes amber the main colour, and `\cover[network]{...}` draws a group of machines on the cover in place of the messages. The colours are at the top of `textbook.sty`. `chapters/new-chapter.tex` is a blank chapter that shows every command.

The problem book (`problem-book`) is a plain, practice-first book. Each section asks a question and answers it with a chain: `\problem`, `\attempt`, how it `\breaks`, the next `\attempt`, until something is `\settled` or `\impossible`.
- **What's in it:** six chapters on distributed systems. Remote calls, clocks, and locks and votes are written out. Total order, transactions and system design have their chains, and `\todo` notes where your lecture notes go.
- **Questions and answers together:** write `\question ... \answer ...` in a `practice` block, or `\part[3]` with marks in an `exam` block. Answers are collected at the back in the same order; click a number to jump between the two.
- **Boxes to fill in:** `\fillin{... \blank{answer} ...}` shows empty boxes in the question and the answers in the solutions.
- **Diagrams in plain words:** `\spacetime[clocks=lamport]{P, Q}{P sends m1, Q gets m1, Q crashes}` draws the diagram and works out the clocks (`lamport` or `vector`). A message that nobody gets is drawn as lost.
- **Schedules:** `\schedule[name=s1]{T1, T2}{T1 reads x, T2 writes x}` draws a schedule, `\precedence{s1}` its precedence graph with cycles in red, and `\verdict{s1}` says whether it is conflict serialisable.
- **Revise from it:** `\chaptersummary` and `\wholebook` print every chain as a table, `\definitions` lists the definitions, and `\mockpaper[time=45 minutes]{label, label}` makes a paper from the exam questions you name.
- **Other subjects:** replace the chapters. `chapters/new-chapter.tex` is a blank one with a prompt in every place.

The study book (`study-book`) is laid out like a published textbook: cover, title page, part pages, full-width lecture openers, a margin column, tabs on the page edge, and a back cover.
- **Add a lecture:** copy `chapters/new-lecture.tex`, fill it in, and add an `\include` line to `main.tex`. The copy has a prompt in every box.
- **See what you can use:** the appendix of the PDF (`chapters/formatting-guide.tex`) shows the formatting next to its source: theorems and proofs, side notes, comparisons, numbered steps, tables, picture pairs, code with output, pseudocode, case studies, quotes. Remove its `\include` line when you are done with it.
- **Change the look:** `theme` (`ocean`, `forest`, `plum`, `ember`, `slate`) and `font` (`palatino`, `libertinus`, `times`) are options at the top of `main.tex`.
- **Collected for you:** `\term{word}{meaning}` explains a word in the margin and adds it to the key terms and the index, `\keyformula` fills the formula sheet, `\question[level=2, marks=4]{q}{a}` the answers at the back, `\textcite` the list of sources, and `\lecture[confidence=3]{...}` the revision tracker.
- **Pictures later:** `\figureimage{name}{caption}` shows a labelled placeholder until `figs/name` exists.
- **Print it:** change `oneside,openany` to `twoside,openright`. Margins and tabs then mirror, and lectures start on right-hand pages.
- **Long book?** Uncomment `\includeonly` in `main.tex` to compile only the lecture you are writing.
- **Started a book with v0.1.7 or earlier?** Create a new study book and copy its `studybook.sty` over the one in your project. Your chapters keep working. For the new front and back pages, copy the matching lines from the new `main.tex` too, along with `refs.bib`.

**Homework & exams**

| Template | What you get |
|---|---|
| `homework` | Problem set: boxed numbered problems, solution blocks with ∎, course/name header, Charter font |
| `exam` | Exam or quiz: points per question, automatic grading table, tick boxes, answer lines. Uncomment `\printanswers` for the answer key |
| `lab-report` | Lab report: experiment details box, siunitx results table, plot with error bars and a fit |
| `essay` | University essay: EB Garamond, cover block with module, tutor and word count, Harvard (author–year) references, footnotes, block quotes |

**Papers & reports**

| Template | What you get |
|---|---|
| `article` | Journal-style paper: Palatino, blue headings, biblatex bibliography, `\cref`, booktabs + siunitx tables |
| `preprint` | arXiv-style preprint: Cochineal + Source Sans, custom title block, author–year citations |
| `conference` | IEEE two-column conference paper: algorithm, pgfplots figure, IEEE-style references |
| `report` | Thesis / dissertation: title page, abstract, contents, lists of figures and tables, big chapter numbers, one file per chapter in `chapters/`, appendix, author–year bibliography |
| `whitepaper` | Business whitepaper: full-bleed cover, executive summary, key-figure cards, pull quote, bar chart |
| `proposal` | Research / grant proposal: summary panel, numbered aims, Gantt timeline, budget table, references |
| `book` | Novel or book: memoir class at 6×9 in, EB Garamond, drop caps, epigraphs, scene breaks, front matter |

**Slides**

| Template | What you get |
|---|---|
| `presentation` | Beamer slides: Moloch theme (modern Metropolis), Fira Sans, 16:9, blocks, two columns, a pgfplots plot, a "Questions?" slide |
| `slides-minimal` | Light, minimal beamer theme: Inter, big type, progress bar, section pages |
| `slides-dark` | Dark tech theme: IBM Plex Sans and Mono, syntax-highlighted code, chart, callouts |

**CV & letters**

| Template | What you get |
|---|---|
| `resume` | One-page résumé: dark sidebar with contact icons, skill bars, experience timeline |
| `cover-letter` | Cover letter that matches `resume` |
| `cv` | Curriculum vitae: moderncv "banking" style with icons. Change the style and colour on lines 6–7 |
| `academic-cv` | Academic CV: Crimson, dates in a left column, numbered publications, "page x of y" |
| `letter` | Formal letter: KOMA-Script, coloured letterhead |

**Posters & figures**

| Template | What you get |
|---|---|
| `poster` | A0 landscape conference poster: three columns, boxed blocks, plot, highlight boxes |
| `poster-portrait` | A0 portrait poster (tcolorbox): title band with QR code, key-result box, plots, heat map |
| `standalone` | Cropped figures for other documents: each `tikzpicture` is one PDF page (a plot and a diagram) |

**Other**

| Template | What you get |
|---|---|
| `minutes` | Meeting minutes: details panel, attendees, numbered agenda items, highlighted decisions; every `\action{...}` is also collected into an action table at the end |
| `invoice` | Invoice: add lines with `\lineitem{description}{qty}{price}`; amounts, subtotal, VAT and total are calculated for you |
| `blank` | A minimal article with nothing extra |

Every template compiles with no errors or warnings.

- **Your name is filled in for you.** It comes from `git config user.name`.
- **The new folder becomes the project root.** The file explorer, search and compilation all work inside it.
- **Add your own template** by making a folder in `templates/` with a `main.tex`. Then add a line for it to the list in `lua/texvim/templates.lua`, with a category and the page(s) to preview. Use `@AUTHOR@`, `@FIRSTNAME@`, `@LASTNAME@` or `@INITIALS@` wherever your name should go. For a picker preview, compile it and save the PDF as `preview.pdf` in the template's folder.

## Keys

### LaTeX (Space l …)
| Key | Action |
|---|---|
| `Space l l` | Start/stop live compiling (it starts on its own when you open a file) |
| `Space l v` | Show the cursor's position in the PDF (forward search) |
| `Space l e` | Full error/warning log |
| `Space l t` | Table of contents sidebar (Enter jumps) |
| `Space l p` | Preview the equation under the cursor in a popup |
| `Space l w` | Detailed word count (texcount); the status bar always shows the total |
| `Space l k` | Stop the compiler |
| `Space l c` / `l C` | Delete aux files / delete aux files and PDF |
| `Space l o` | Raw compiler output |
| `Space l s` / `l i` | Compiler status / VimTeX info |
| `Space l m` | Toggle main file (multi-file projects) |
| `Space l d` | Open package documentation (texdoc) |
| `Space l n` | New project from a template |
| `Space u a` | Turn auto-save / live compile on or off |

### Editing LaTeX (VimTeX)
| Key | Action |
|---|---|
| `cse` / `dse` | Change / delete the surrounding environment (`itemize` → `enumerate`) |
| `tse` | Toggle starred environment (`equation` ↔ `equation*`) |
| `csc` / `dsc` | Change / delete the surrounding command (`\textbf{x}` → `x`) |
| `cs$` / `ds$` | Change / delete the surrounding math |
| `tsf` | Toggle `\frac{a}{b}` ↔ `a/b` |
| `tsd` | Toggle `(` ↔ `\left(` |
| `]]` (insert mode) | Close the current environment |
| `ie` `ae` / `i$` `a$` / `ic` `ac` / `id` `ad` | Text objects: environment / math / command / delimiters (e.g. `vie`, `ci$`, `da$`) |
| `]]` `[[` / `]m` `[m` / `]n` `[n` | Next/prev section / environment / math |
| `%` | Jump between matching `\begin`/`\end` or brackets |
| `Space c E` | Rename the environment at the cursor (begin and end together) |
| `Space c r` | Rename a `\label` and every `\ref` to it, across files |
| `gd` / `gr` / `K` | Go to a label's or command's definition / list references / documentation |

### Completion (like Overleaf)
- Type `\` and the menu opens with commands. Inside `\cite{`, `\ref{`/`\cref{`, `\begin{`, `\usepackage{` and `\includegraphics{` it suggests bib keys, labels (from every file), environments, packages and files.
- **Enter** or **Tab** accepts.
  - While you're writing normal text nothing is pre-selected, so Enter always makes a new line.
- **Ctrl+Space** opens the menu. **Ctrl+E** closes it. **↑ / ↓** move through it.

### Snippets
Pick these from the completion menu with Tab. Then Tab / Shift+Tab (or Ctrl+J / Ctrl+K) jump between the fields.

`beg` `ali` `eq` `fig` `tab` `item` `enum` `sec` `ssec` `thm` `prf`, plus many more.

Some snippets **expand automatically** as you type.

In text:
| Type | Get |
|---|---|
| `mk` | `\( … \)` inline math |
| `dm` | `\[ … \]` display math |
| `tii` / `tbb` | `\textit{}` / `\textbf{}` |

Select text, press Tab, then type `tbb` to wrap the selection.

Inside math:
| Type | Get | Type | Get |
|---|---|---|---|
| `//` | `\frac{}{}` | `a/` | `\frac{a}{}` |
| `sr` | `^2` | `cb` | `^3` |
| `td` | `^{}` | `__` | `_{}` |
| `x1` | `x_{1}` | `xnn` / `xii` | `x_n` / `x_i` |
| `RR` `NN` `ZZ` `QQ` | `\mathbb{R}` … | `bb` | `\mathbb{}` |
| `<=` `>=` `!=` | `\le` `\ge` `\neq` | `->` `=>` `iff` | `\to` `\implies` `\iff` |
| `xx` / `**` | `\times` / `\cdot` | `...` | `\ldots` |
| `ooo` | `\infty` | `sq` | `\sqrt{}` |
| `sum` `prod` `lim` `dint` | with limits | `pd` / `part` | partial derivative |
| `lr(` `lr[` `lr{` | `\left( … \right)` etc. | `abs` / `norm` | absolute value / norm |
| `xbar` `xhat` | `\overline{x}` `\hat{x}` | `pmat` `bmat` `case` | matrices / cases |
| `EE` `AA` `inn` `notin` | `\exists` `\forall` `\in` `\notin` | `invs` | `^{-1}` |

- Typing a command by hand (`\vec`, `\int`, `\mathbb` …) is never changed.
- Watch out: `dm`/`mk` also fire at the start of a word (so "dmitri" → display math). Press `u` in normal mode to undo.
- Add your own in `luasnippets/tex.lua`.

### Spelling & grammar
- Spelling mistakes are underlined as you type.
  - `z=` shows suggestions (or `Space s =` for a picker).
  - `zg` adds the word to your dictionary.
  - `]s` / `[s` jump to the next / previous mistake.
  - `Space u s` turns spelling on or off.
- Grammar (LanguageTool) appears as faint underlines after each save. `Space c d` shows the message.
  - `Space c a` offers fixes, "Disable rule" and "Hide false positive". These choices are saved in `spell/ltex.json`.
  - `Space u g` turns grammar checking on or off.
- `Space c l` runs chktex style warnings on demand. `Space c L` clears them.

### Files, search, git
| Key | Action |
|---|---|
| `Space f p` | Open a project: search your projects by name (`p` on the start screen, or `:TexOpen [folder]`) |
| `Space f o` | Browse to any folder and open it (`o` on the start screen). Enter goes in, Backspace goes up, "Open this folder" opens it |
| `Space Space` | Find file |
| `Space e` | File explorer |
| `Space /` | Search the whole project |
| `Space f r` / `f b` | Recent files / open buffers |
| `Space s b` | Search in this file |
| `Space s s` | Jump to a section or label (document symbols) |
| `Space c s` | Outline panel |
| `Space x x` / `x X` | Problems in this file / whole project |
| `Space g g` | lazygit (commit, diff, push) |
| `Space g s` / `g l` | Git status / log. The gutter marks changed lines. |
| `Shift+H` / `Shift+L` | Previous / next open file |
| `Space b d` | Close file |
| `Ctrl+H/J/K/L` | Move between splits |
| `s` + 2 chars | Jump anywhere on screen (flash) |
| `gsa` / `gsd` / `gsr` | Add / delete / replace surrounding brackets or quotes |
| `gcc` | Comment / uncomment a line with `%` |
| `Space t` or `Ctrl+/` | Terminal, in the current project's folder (`t` on the start screen). `Ctrl+/` hides it |
| `Space q s` | Restore last session |
| `Space q q` | Quit |

### Other toggles
| Key | Action |
|---|---|
| `Space u c` | Conceal: show `α` instead of `\alpha` and so on |
| `Space u w` | Line wrap |
| `Space c f` | Format with latexindent |
| `Space u f` | Format on manual save (off by default) |
| `Space n` | Notification history |

## Files
| Path | What it holds |
|---|---|
| `lua/plugins/*.lua` | Plugin setup: VimTeX, LSP, completion, UI, editor |
| `lua/texvim/live.lua` | Overleaf behaviour: auto-save, auto-compile, inline errors, word count |
| `lua/texvim/ltex.lua` | Grammar code actions |
| `lua/texvim/viewer.lua` | Connects Neovim to TexView: open, reload, forward search, auto-build |
| `installer/` | The Windows installer: Inno Setup script, the texvim window's setup (`texvim.lua`), the TeX Live installer script and selection, the Windows test |
| `bin/texvim`, `bin/texvim.cmd` | Launchers for macOS/Linux and Windows: they work wherever this folder is |
| `lua/texvim/web.lua`, `viewer/web/` | TexView Web (Windows, Linux): the server in Neovim, and the viewer page with PDF.js bundled |
| `lua/texvim/health.lua` | `:checkhealth texvim` |
| `viewer/*.swift` | TexView source (`viewer/build.sh` builds it): `Viewer` window, `PagesView` drawing and mouse, `Sidebar`, `Highlights`, `Presentation`, `Render`, `App` menus |
| `latexmkrc` | Passed to latexmk: settings that make copy and search work, without changing how pages look |
| `luasnippets/tex.lua` | Your snippets |
| `templates/<name>/` | Project templates; `preview.pdf` is the compiled sample shown in the picker, `preview.png` its picture for Windows/Linux (remake with `texview --preview-png preview.pdf preview.png 1 760 1050 1f2335`) |
| `lua/texvim/templates.lua` | Template list, picker, `:TexNew` |
| `spell/` | Your dictionary (`en.utf-8.add`) and grammar choices |

`:Lazy` updates plugins. `:Mason` manages language servers.
