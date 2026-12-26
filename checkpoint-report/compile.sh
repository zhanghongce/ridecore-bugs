src=../tmp/src/fpga
files=()
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v) continue;; esac
  files+=("$f")
done
iverilog -g2012 -I"$src" -s repro -o repro.vvp repro.v "${files[@]}"
vvp repro.vvp +control   # passes, x1=52 x2=53
vvp repro.vvp            # assertion fails, x1=52 x2=1
