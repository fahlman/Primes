# usage: inspect.sh, inside swift:6.4.4: the instructions in marking functions, chunks marked by lane and as a whole.
set -u
mkdir /tmp/s
for v in asm-lanes asm; do
  sed 's/^    func runSieve() {/    func unused() {} ; func runSieve() { } ; func old() {/' experiment/integer-generics/$v.swift > /tmp/s/$v.swift
  (cd /tmp/s; swiftc $([ $v = asm ] && echo "-enable-experimental-feature BuiltinModule") -O -whole-module-optimization -parse-as-library -target-cpu znver5 -c $v.swift -o $v.o && objdump -dr --no-show-raw-insn $v.o > $v.s) &
done; wait; cd /tmp/s
body() { awk -v f="<$2>:" '$2 == f { on = 1; next } on && /^$/ { exit } on { print }' $1.s; }
for v in asm-lanes asm; do for f in w256p67 w256p79 w256p97 w512p67 w512p79 w512p97; do
  body $v $f > $v.$f
  if [ "$(wc -l < $v.$f)" -lt 9 ]; then t=$(grep -m1 -o 'R_X86_64_[A-Z0-9]*[[:space:]].*' $v.$f | awk '{ print $2 }' | sed 's/-0x[0-9a-f]*$//'); body $v "$t" > $v.$f; fi
  grep -v 'R_X86' $v.$f > t; mv t $v.$f
  echo "count $v $f $(wc -l < $v.$f) instructions: $(awk -F'\t' '{ split($2, a, " "); n[a[1]]++ } END { for (k in n) print n[k], k }' $v.$f | sort -rn | head -10 | tr '\n' ',')"
done; done
for v in asm-lanes asm; do [ -s $v.o ] && echo "count built $v"; done; find /usr -path "*clang*include*" -name "module.modulemap" | head -5; grep -n "_Builtin_intrinsics" -A12 $(find /usr -path "*clang*include*" -name "module.modulemap" | head -1) | head -60; echo "dump"; grep -n -m1 -A30 'ymm' asm-lanes.w256p79 | cut -c1-110; echo; grep -n -m1 -A16 'ymm' asm.w256p79 | cut -c1-110; echo done
