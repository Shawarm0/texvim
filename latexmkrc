# latexmk settings for texvim (passed with -r by lua/plugins/vimtex.lua; your own
# ~/.latexmkrc and project latexmkrc files are still read first).
#
# pdfTeX does not normally write space characters into the PDF: viewers have to guess where
# words end, and macOS PDFKit (used by TexView) guesses badly, so copied text came out as
# "Thistemplategivesyou...". These pdfTeX settings put real spaces and proper Unicode into
# the PDF, so copy & paste and search work in every viewer. The output looks identical.
# (XeLaTeX and LuaLaTeX ignore this: \pdfinterwordspaceon only exists in pdfTeX.)
$pre_tex_code = '\ifdefined\pdfinterwordspaceon\pdfinterwordspaceon\pdfgentounicode=1\AtBeginDocument{\input{glyphtounicode}}\fi';
$pdflatex = 'pdflatex %O %P';
