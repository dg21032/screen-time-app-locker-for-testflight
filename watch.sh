# Notes how busy Holdfast and the Mac are, and records what Holdfast is doing when it's stuck.
hot=0; seen=0; n=0
while sleep 3; do
  p=$(pgrep -f 'Holdfast.app/Holdfast$|Holdfast.app/Holdfast ' | head -1); [ -n "$p" ] || continue
  cpu=$(ps -o %cpu= -p "$p" | cut -d. -f1 | tr -d ' '); [ -n "$cpu" ] || continue
  echo "$(date +%T) pid $p cpu $cpu load$(sysctl -n vm.loadavg) | $(ps -Ao %cpu,comm -r | sed -n 2,4p | awk '{n=split($0,a,"/"); print $1, a[n]}' | tr '\n' ';')"
  if [ "$cpu" -gt 70 ]; then hot=$((hot+1)); else hot=0; fi
  now=$(grep -cE 'retry 1\)' test.log)
  if [ $n -lt 6 ] && { [ $hot = 4 ] || [ $hot = 12 ] || [ "$now" -gt "$seen" ]; }; then
    n=$((n+1)); echo "SAMPLING hot=$hot stalls=$now"; sample "$p" 2 -file "sample-$n.txt" >/dev/null 2>&1
  fi
  seen=$now
done
