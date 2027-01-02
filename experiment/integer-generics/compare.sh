# usage: compare.sh VERSION..., on the runner. Builds the merged sieve and each version the
# way the image does, then times them in turn in the slim image. A shell script because it
# only starts containers, compilers and the built programs.
set -euo pipefail
X=experiment/integer-generics; P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8
mkdir -p /tmp/work; : > /tmp/work/none
cp $P/Sources/PrimeSieveSwift/PrimeSieve.swift /tmp/work/merged.swift; : > /tmp/work/merged.flags
for v in "$@"; do cp $X/$v.swift /tmp/work/; cp $X/$v.flags /tmp/work/ 2>/dev/null || : > /tmp/work/$v.flags; done
(cd /tmp/work; sha256sum *.swift; wc -l *.swift; grep . *.flags || true)
docker pull -q swift:6.4.4; docker pull -q swift:6.4.4-slim; docker image inspect swift:6.4.4 swift:6.4.4-slim --format '{{json .RepoDigests}}'
docker run --rm -v "$PWD:/w:ro" -v /tmp/work:/tmp/work -e P="$P" swift:6.4.4 bash -euc '
  for v in merged "$@"; do
    cp -a /w/$P /tmp/$v; cp /tmp/work/$v.swift /tmp/$v/Sources/PrimeSieveSwift/PrimeSieve.swift
    extra=""; for f in $(cat /tmp/work/$v.flags); do extra="$extra -Xswiftc $f"; done
    build() { swift build -c release --package-path /tmp/$v -Xswiftc -O -Xswiftc -whole-module-optimization -Xswiftc -target-cpu -Xswiftc native $extra; }
    build > /tmp/$v.log 2>&1 || { tail -30 /tmp/$v.log; exit 1; }
    # Build time: the sieve module and its link again, alone on the machine.
    for n in 1 2 3; do
      echo "// $n" >> /tmp/$v/Sources/PrimeSieveSwift/main.swift; s=$(date +%s%N); build > /tmp/$v.log 2>&1; e=$(date +%s%N)
      echo "build variant=$v try=$n ms=$(( (e - s) / 1000000 ))"
    done
    cp /tmp/$v/.build/release/PrimeSieveSwift /tmp/work/$v
    echo "size variant=$v text=$(size -A /tmp/work/$v | awk "\$1 == \".text\" { print \$2 }") file=$(stat -c %s /tmp/work/$v)"
  done' build "$@"
(cd /tmp/work; sha256sum merged "$@")
docker run --rm --network none -v /tmp/work:/tmp/work:ro swift:6.4.4-slim bash -euc '
  versions=(merged "$@"); n=${#versions[@]}
  for round in 1 2 3 4 5 6; do for ((i = 0; i < n; i++)); do
    # Each version takes each place in turn, and every other round runs backwards.
    k=$(( round % 2 ? (i + round / 2) % n : (n - 1 - i + round / 2) % n )); v=${versions[k]}
    out=$(/tmp/work/$v --time 4 2>&1 | tr "\n" " ")
    [[ $out == *"Count: 78498, Valid: true"*"algorithm=base,faithful=yes,bits=1"* ]] || { echo "BAD $v: $out"; exit 1; }
    echo "round=$round variant=$v :: $out"
  done; done' run "$@"
