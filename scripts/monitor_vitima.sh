#!/bin/bash
# Roda na VM ddos-victim. Amostra CPU e conexões na porta 80 a cada 0,5s.
# Uso: ./monitor_vitima.sh <nome_do_cenario>
SCENARIO=$1
FILE=~/metrics_victim.csv
[ -f "$FILE" ] || echo "timestamp,scenario,cpu_pct,conn_80" > "$FILE"
while true; do
  TS=$(date +%s.%N)
  CPU=$(vmstat 1 2 | tail -1 | awk '{print 100-$15}')
  CONN=$(ss -tn 2>/dev/null | grep -c ':80 ')
  echo "$TS,$SCENARIO,$CPU,$CONN" >> "$FILE"
  sleep 0.5
done
