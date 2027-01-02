# usage: inspect.sh, inside swift:6.4.4: which LLVM pass splits the chunks of one marking function.
set -u
mkdir /tmp/s; sed 's/^    func runSieve() {/    func runSieve() { } ; private func old() {/' experiment/integer-generics/asm.swift > /tmp/s/a.swift; cd /tmp/s
swiftc -O -whole-module-optimization -parse-as-library -target-cpu znver5 -emit-ir -Xllvm -print-after-all a.swift -o a.ll 2> passes.txt
wc -l passes.txt | head -1
cat > count.awk <<'A'
function show() { if (name != "" && n > 20) { k = ins "/" ext "/" vor "/" sor "/" ld "/" n; key = fn; if (k != last[key]) { printf "pass %-46s %-10s insert/extract/vector-or/scalar-or/vector-load/lines %s\n", substr(name, 1, 46), fn, k; last[key] = k } } }
/^; \*\*\* IR Dump After/ { show(); name = $5; for (i = 6; i <= NF; i++) if ($i != "***") name = name " " $i; fn = ""; n = ins = ext = vor = sor = ld = 0; next }
/^define / { show(); n = ins = ext = vor = sor = ld = 0; fn = ""; if (match($0, /w(256|512)p79/)) fn = substr($0, RSTART, RLENGTH); next }
/^}/ { if (fn != "") show(); fn = ""; n = 0; next }
fn != "" { n++; if (/insertelement/) ins++; if (/extractelement/) ext++; if (/ or (disjoint )?<[48] x i64>/) vor++; if (/ or (disjoint )?i64/) sor++; if (/load <[48] x i64>/) ld++ }
A
awk -f count.awk passes.txt | head -90
