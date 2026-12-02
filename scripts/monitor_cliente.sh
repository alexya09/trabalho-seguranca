#!/bin/bash
# Roda na VM ddos-cliente. Amostra codigo HTTP e tempo de resposta a cada 0,5s.
# Uso: ./monitor_cliente.sh <nome_do_cenario> [ip_da_vitima]
SCENARIO=$1
VICTIM=${2:-10.10.10.10}
FILE=~/metrics_client.csv
[ -f "$FILE" ] || echo "timestamp,scenario,http_code,time_ms" > "$FILE"
while true; do
  TS=$(date +%s.%N)
  RESULT=$(curl -s -o /dev/null -w "%{http_code},%{time_total}" --max-time 3 "http://$VICTIM")
  CODE=$(echo "$RESULT" | cut -d, -f1)
  TIME=$(echo "$RESULT" | cut -d, -f2)
  [ -z "$CODE" ] && CODE="000"
  TIME_MS=$(echo "$TIME * 1000" | bc 2>/dev/null)
  echo "$TS,$SCENARIO,$CODE,$TIME_MS" >> "$FILE"
  sleep 0.5
done
