# Coreutils paints sticky and world-writable directories with a green background
# (palette color 2) behind dark text. That block is heavy on the light theme, so
# draw the name in theme green instead of filling the cell behind it.
if command -v dircolors > /dev/null 2>&1 && dircolors_init="$(dircolors -b)"; then
	eval "${dircolors_init}"
fi
LS_COLORS="${LS_COLORS:+${LS_COLORS}:}tw=01;04;32:ow=01;32"
export LS_COLORS
