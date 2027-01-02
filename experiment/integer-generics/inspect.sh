# usage: inspect.sh SOURCE, inside swift:6.4.4: the instructions in each marking function, for the newest AMD processor.
set -u
mkdir /tmp/s; cp experiment/integer-generics/$1.swift /tmp/s/PrimeSieve.swift; cd /tmp/s
for c in znver5 znver4 sapphirerapids; do
  swiftc -O -whole-module-optimization -parse-as-library -target-cpu $c -c PrimeSieve.swift -o $c.o || exit 1
  objdump -d --no-show-raw-insn $c.o > $c.s
  for f in w256p67 w256p73 w256p79 w256p97 w256p113 w512p67 w512p73 w512p79 w512p97 w512p113; do
    awk -v f="<$f>:" '$2 == f { on = 1; next } on && /^$/ { exit } on { print }' $c.s > $f.$c
    echo "count $c $f $(wc -l < $f.$c) instructions: $(awk -F'\t' '{ split($2, a, " "); n[a[1]]++ } END { for (k in n) print n[k], k }' $f.$c | sort -rn | head -9 | tr '\n' ',')"
  done
done
for f in w256p67 w256p79; do echo "dump $f"; grep -n -B2 -A60 'j[a-z]* ' $f.znver5 | sed -n '/ymm/p' | head -60 | cut -c1-120; done
