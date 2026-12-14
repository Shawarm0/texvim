# latexmk settings for texvim (passed with -r by lua/plugins/vimtex.lua; your own
# ~/.latexmkrc and project latexmkrc files are still read first).
#
# Both settings only affect copy & paste and search, not how pages look:
#  * \pdfgentounicode + glyphtounicode: copied ligatures, accents and symbols are proper Unicode.
#  * \pdfobjcompresslevel=0: font entries stay readable, so TexView (macOS) can work out where the
#    spaces between words are (see viewer/SpaceWidths.swift).
# Don't use \pdfinterwordspaceon for this: pdfTeX prints some of those spaces in the wrong font,
# which puts boxes after maths, swallows spaces and shifts letters (Libertinus, newtx, newpx).
# (XeLaTeX and LuaLaTeX ignore this: \pdfgentounicode only exists in pdfTeX.)
$pre_tex_code = '\ifdefined\pdfgentounicode\pdfgentounicode=1\pdfobjcompresslevel=0\AtBeginDocument{\input{glyphtounicode}}\fi';
$pdflatex = 'pdflatex %O %P';
