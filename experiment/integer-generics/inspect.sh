# usage: inspect.sh, inside swift:6.4.4: the instructions in marking functions, chunks marked by lane and as a whole.
set -u
mkdir /tmp/s
for v in asm-lanes asm; do
  sed 's/^    func runSieve() {/    func unused() {} ; func runSieve() { } ; func old() {/' experiment/integer-generics/$v.swift > /tmp/s/$v.swift
  (cd /tmp/s; swiftc -O -whole-module-optimization -parse-as-library -target-cpu znver5 -c $v.swift -o $v.o && objdump -d --no-show-raw-insn $v.o > $v.s) &
done; wait; cd /tmp/s
for v in asm-lanes asm; do for f in w256p67 w256p79 w256p97 w512p67 w512p79 w512p97; do
  t=$(awk -v f="<$f>:" '$2 == f { on = 1; next } on && /^$/ { exit } on && /jmp/ && NR { print $NF; exit }' $v.s); n=$(awk -v f="<$f>:" '$2 == f { on = 1; next } on && /^$/ { exit } on { c++ } END { print c }' $v.s)
  [ "$n" -lt 9 ] && g="$t" || g="<$f>"
  awk -v f="$g:" '$2 == f { on = 1; next } on && /^$/ { exit } on { print }' $v.s > $v.$f
  echo "count $v $f $(wc -l < $v.$f) instructions: $(awk -F'\t' '{ split($2, a, " "); n[a[1]]++ } END { for (k in n) print n[k], k }' $v.$f | sort -rn | head -10 | tr '\n' ',')"
done; done
echo "dump"; grep -n -m1 -A30 'ymm' asm-lanes.w256p79 | cut -c1-110; echo; grep -n -m1 -A16 'ymm' asm.w256p79 | cut -c1-110; echo done
