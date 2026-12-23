#!/usr/bin/env bash
# Output: name<TAB>protocol<TAB>server<TAB>username<TAB>file
for f in "$HOME"/.local/share/remmina/*.remmina; do
  [ -e "$f" ] || continue
  awk -F= -v f="$f" '
    $1=="name"{n=substr($0,6)}
    $1=="protocol"{p=$2}
    $1=="server"{s=substr($0,8)}
    $1=="username"{u=substr($0,10)}
    $1=="ssh_username" && u==""{su=substr($0,14)}
    END{
      if(n=="") {n=f; sub(".*/","",n); sub(".remmina$","",n)}
      if(u=="") u=su
      gsub(/\t/, " ", n); gsub(/\t/, " ", p); gsub(/\t/, " ", s); gsub(/\t/, " ", u)
      printf "%s\t%s\t%s\t%s\t%s\n", n, p, s, u, f
    }' "$f"
done | sort -f
