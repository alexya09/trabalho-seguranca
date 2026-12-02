# Detecção e Mitigação de DoS/DDoS em Laboratório Isolado

Trabalho acadêmico (Segurança em Redes): ambiente isolado em VirtualBox para executar
ataques de DoS volumétrico (SYN flood) e de camada de aplicação (slowloris),
implementar contramedidas (nftables, Nginx, Suricata) e comparar métricas
antes/depois da mitigação.

## Resultado final (dados reais coletados)

Gerado por `scripts/consolidar_resultados.py` a partir de `data/metrics_client.csv`
e `data/metrics_victim.csv` (dados brutos de todas as rodadas, sem edição manual).

| Cenário | Tempo resp. (ms) | Disponibilidade (%) | CPU vítima (%) | Conexões porta 80 |
|---|---|---|---|---|
| baseline | 4.40 | 100.00 | 2.45 | 0.00 |
| syn_flood_sem_mitigacao | 145.72 | 95.68 | 3.57 | 20.24 |
| syn_flood_com_mitigacao | 129.76 | 95.93 | 7.97 | 0.00 |
| slowloris_sem_mitigacao | 5.82 | 100.00 | 3.26 | 71.05 |
| slowloris_com_mitigacao | 6.63 | 100.00 | 3.33 | 42.15 |

(valores médios por cenário; tabela completa em `data/tabela_final.csv`)

### Discussão dos resultados

- **SYN flood**: o nftables zerou as conexões estabelecidas na porta 80 durante
  o ataque (`conn_80` caiu de 20.24 para 0.00), confirmando que o rate limiting
  impediu o handshake de se completar. Porém a **disponibilidade do cliente não
  melhorou de forma significativa** (95.68% → 95.93%) e a **CPU da vítima mais
  que dobrou** (3.57% → 7.97%). Hipótese: a primeira regra do nftables
  (`configs/nftables/nftables.conf`) limita o SYN **globalmente**, não por IP de
  origem — o atacante sozinho consome essa cota, derrubando também SYNs
  legítimos do cliente, e o processamento extra de descarte eleva a CPU.
  Melhoria sugerida: aplicar rate limit por `ip saddr` já na primeira regra.
- **Slowloris**: tempo de resposta e disponibilidade praticamente não mudaram
  entre sem/com mitigação — em nenhum dos dois cenários o cliente teve timeout.
  O `conn_80` ficou alto nos dois casos (71 sem mitigação, 42 com mitigação),
  sugerindo que o ataque não foi agressivo/longo o suficiente para saturar o
  Nginx neste ambiente, mesmo sem os ajustes de `limit_conn`/timeouts.

## Arquitetura

```
                [ intnet-dos ] — Rede Interna VirtualBox (10.10.10.0/24)
                        │
      ┌─────────────────┼─────────────────┐
      │                 │                 │
 ddos-attacker      ddos-victim       ddos-cliente
 10.10.10.20        10.10.10.10        10.10.10.30
 (hping3,           (Nginx,            (curl em loop —
  slowloris)         nftables,          "cliente legítimo")
                      Suricata)
      │                 │                 │
      └── Adaptador 2 (Bridge, IP próprio da rede física do host) ──┘
                         (acesso à internet para apt/git)
```

Hipervisor: **Oracle VirtualBox**. 3 VMs Ubuntu Server, especificações
confirmadas no VirtualBox Gerenciador (podem variar levemente entre as VMs):

| Item | Valor |
|---|---|
| Hipervisor | Oracle VirtualBox |
| Sistema operacional (guest) | Ubuntu 25.04 "Plucky Puffin" (64-bit) |
| Memória RAM | 2048 MB |
| Processadores (vCPUs) | 2 |
| Aceleração | Paginação Aninhada, Paravirtualização KVM |
| Vídeo | VMSVGA, 16 MB |
| Armazenamento | Controladora SATA, disco `.vdi` de 25 GB (dinamicamente alocado) |
| Adaptador 1 | Intel PRO/1000 MT Desktop — Rede Interna `intnet-dos` |
| Adaptador 2 | Intel PRO/1000 MT Desktop — Bridge (acesso à internet) |
| Pastas compartilhadas | 1 configurada na VM `ddos-cliente` (ver nota abaixo) |

> **Nota sobre pasta compartilhada**: a VM `ddos-cliente` tem uma pasta
> compartilhada configurada no VirtualBox, mas ela **não monta
> automaticamente** (Guest Additions não faz o automount nesse ambiente) —
> é necessário montar manualmente dentro da VM, por exemplo:
> ```bash
> sudo mount -t vboxsf <nome_da_pasta_compartilhada> /mnt/compartilhada
> ```
> (o nome exato da pasta é definido nas Configurações da VM → Pastas
> Compartilhadas). Essa é uma alternativa ao método do
> `python3 -m http.server` usado neste trabalho para extrair os CSVs
> (ver `docs/contexto_trabalho_ddos.md`, seção 8) — ambos funcionam.

Detalhes completos (histórico de problemas, decisões e todo o processo
passo a passo) em `docs/contexto_trabalho_ddos.md`.

## Estrutura do repositório

```
.
├── README.md
├── scripts/
│   ├── monitor_vitima.sh          # roda na VM ddos-victim
│   ├── monitor_cliente.sh         # roda na VM ddos-cliente
│   ├── consolidar_resultados.py   # gera data/tabela_final.csv
│   └── monitor_dos_painel_opcional.py  # painel web (não usado no pipeline final)
├── configs/
│   ├── netplan/                   # config de rede de cada VM
│   ├── nftables/nftables.conf     # rate limiting (contramedida 1)
│   └── nginx/*.conf               # limites de conexão/timeout (contramedida 2)
├── data/
│   ├── metrics_victim.csv         # dados brutos coletados (CPU, conexões)
│   ├── metrics_client.csv         # dados brutos coletados (latência, disponibilidade)
│   └── tabela_final.csv           # tabela consolidada (gerada pelo script)
└── docs/
    └── contexto_trabalho_ddos.md  # documentação técnica completa do processo
```

## Como reproduzir

Pré-requisitos: Oracle VirtualBox, 3 VMs Ubuntu Server com rede interna
`intnet-dos` (10.10.10.0/24) e um segundo adaptador em modo **Bridge** (NAT
simples/Rede NAT do VirtualBox apresentou falha persistente de DHCP neste
ambiente — ver `docs/contexto_trabalho_ddos.md`, seção 10).

1. **Vítima** (`ddos-victim`, 10.10.10.10): aplicar `configs/netplan/*.yaml`,
   instalar Nginx, copiar `scripts/monitor_vitima.sh`.
2. **Atacante** (`ddos-attacker`, 10.10.10.20): aplicar netplan, instalar
   `hping3`, clonar `https://github.com/gkbrk/slowloris.git`.
3. **Cliente** (`ddos-cliente`, 10.10.10.30): aplicar netplan, copiar
   `scripts/monitor_cliente.sh`.
4. Para cada cenário (`baseline`, `syn_flood_sem_mitigacao`,
   `slowloris_sem_mitigacao`), rodar simultaneamente:
   ```bash
   # na vítima
   ./monitor_vitima.sh <cenario>
   # no cliente
   ./monitor_cliente.sh <cenario>
   # no atacante (pular no baseline)
   sudo hping3 -S -p 80 --flood 10.10.10.10          # SYN flood
   python3 slowloris/slowloris.py 10.10.10.10         # slowloris
   ```
5. Aplicar as contramedidas na vítima:
   ```bash
   sudo apt install nftables suricata -y
   sudo nft -f configs/nftables/nftables.conf
   sudo systemctl enable --now nftables
   # inserir configs/nginx/http_block_snippet.conf em /etc/nginx/nginx.conf (bloco http{})
   # inserir configs/nginx/server_block_snippet.conf em /etc/nginx/sites-enabled/default (bloco server{})
   sudo nginx -t && sudo systemctl reload nginx
   sudo systemctl enable --now suricata && sudo suricata-update && sudo systemctl restart suricata
   ```
6. Repetir o passo 4 com os cenários `syn_flood_com_mitigacao` e
   `slowloris_com_mitigacao`.
7. Copiar os CSVs das VMs para este repositório (`data/`) e rodar:
   ```bash
   pip install pandas
   python3 scripts/consolidar_resultados.py data/metrics_client.csv data/metrics_victim.csv
   ```

## Status

- [x] Baseline, SYN flood (sem/com mitigação) e slowloris (sem/com mitigação) executados
- [x] nftables e ajustes de Nginx aplicados e testados
- [x] Tabela final consolidada
- [ ] Suricata — instalação/validação ainda não confirmada nesta rodada
- [ ] Ajuste do nftables para rate limit por IP já na regra genérica de SYN (ver discussão acima)

Documentação técnica completa (histórico de decisões, problemas e soluções,
passo a passo detalhado): [`docs/contexto_trabalho_ddos.md`](docs/contexto_trabalho_ddos.md)
