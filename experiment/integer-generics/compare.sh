# usage: compare.sh VERSION..., on the runner. Builds the merged sieve and each version the
# way the image does, then times them in turn in the slim image. A shell script because it
# only starts containers, compilers and the built programs.
set -euo pipefail
X=experiment/integer-generics; P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8
mkdir -p /tmp/work
cp $P/Sources/PrimeSieveSwift/PrimeSieve.swift /tmp/work/merged.swift
cp $P/Package.swift /tmp/work/merged.package
# Both versions are chosen.swift; their packages differ in the settings they pick.
for v in "$@"; do cp $X/chosen.swift /tmp/work/$v.swift; cp $X/$v.package /tmp/work/; done
(cd /tmp/work; sha256sum *.swift *.package; wc -l *.swift *.package)
docker pull -q swift:6.4.4; docker pull -q swift:6.4.4-slim; docker image inspect swift:6.4.4 swift:6.4.4-slim --format '{{json .RepoDigests}}'
docker run --rm -v "$PWD:/w:ro" -v /tmp/work:/tmp/work -e P="$P" swift:6.4.4 bash -euc '
  for v in merged "$@"; do
    cp -a /w/$P /tmp/$v; cp /tmp/work/$v.swift /tmp/$v/Sources/PrimeSieveSwift/PrimeSieve.swift
    cp /tmp/work/$v.package /tmp/$v/Package.swift
    build() { swift build -v -c release --package-path /tmp/$v -Xswiftc -O -Xswiftc -whole-module-optimization -Xswiftc -target-cpu -Xswiftc native; }
    build > /tmp/$v.log 2>&1 || { tail -30 /tmp/$v.log; exit 1; }
    echo "setting variant=$v $(grep -o -- "-DCHUNKS_[0-9A-Z_]*" /tmp/$v.log | sort -u | tr "\n" " ")"
    # Build time: the sieve module and its link again, alone on the machine.
    for n in 1 2; do
      echo "// $n" >> /tmp/$v/Sources/PrimeSieveSwift/main.swift; s=$(date +%s%N); build > /tmp/$v.log 2>&1; e=$(date +%s%N)
      echo "build variant=$v try=$n ms=$(( (e - s) / 1000000 ))"
    done
    cp /tmp/$v/.build/release/PrimeSieveSwift /tmp/work/$v
    echo "size variant=$v text=$(size -A /tmp/work/$v | awk "\$1 == \".text\" { print \$2 }") file=$(stat -c %s /tmp/work/$v)"
  done' build "$@"
(cd /tmp/work; sha256sum merged "$@")
docker run --rm --network none -v /tmp/work:/tmp/work:ro swift:6.4.4-slim bash -euc '
  versions=(merged "$@"); n=${#versions[@]}
  for round in 1 2 3 4 5 6 7 8 9 10; do for ((i = 0; i < n; i++)); do
    # Every other round runs backwards.
    v=${versions[round % 2 ? i : n - 1 - i]}
    out=$(/tmp/work/$v --time 4 2>&1 | tr "\n" " ")
    [[ $out == *"Count: 78498, Valid: true"*"algorithm=base,faithful=yes,bits=1"* ]] || { echo "BAD $v: $out"; exit 1; }
    echo "round=$round variant=$v :: $out"
  done; done' run "$@"
