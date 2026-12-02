# Mission 243 C10 — Subagente D — Falhas / avisos

Device TCL `JRK7AINR9DIJEQ8P` · APK 2047 · 2026-11-12  
Provas em `PROVAS/SD_*`

---

## FAIL

### D-F01 — Back no player GRAVADO sai da app
- **O quê:** Com GRAVADO aberto, `KEYCODE_BACK` leva ao **launcher** Android, não à Home Diretos.
- **Esperado:** Voltar à lista Diretos (como o X).
- **Prova:** `SD_04_back_from_gravado` (launcher) vs `SD_07_after_close_x` (X OK).
- **Severidade:** Alta (perda de contexto / parece crash).

### D-F02 — Tap em notificação não cumpre o CTA do texto
- **O quê:** Notificação diz «Abre Encomendas e Compras para pagar ou cancelar» / «gostou do seu artigo», mas o tap abre **Home → Diretos**.
- **Esperado:** Encomendas/Compras ou detalhe do artigo / thread relevante.
- **Prova:** `SD_27_notif_result` (texto) + `SD_29_notif_tap_dest` (destino = Diretos).
- **Severidade:** Alta (CTA mentiroso).

### D-F03 — Texto de notificação concatenado / incoerente
- **O quê:** Duas notificações mostram o mesmo bloco:

  `Ana Marques gostou do seu artigo: Tens uma encomenda pendente. Abre Encomendas e Compras…`

  Mistura «gostou do artigo» com lembrete de encomenda pendente.
- **Esperado:** Uma intenção clara por notificação (like **ou** encomenda), copy limpa.
- **Prova:** `SD_27_notif_result`, `SD_31_bell_opens_notif`.
- **Severidade:** Média–Alta (confiança / UX).

---

## PASS COM AVISO

### D-A01 — «A decorrer agora» só com GRAVADO
- Secção sugere lives a decorrer; na sessão só havia **GRAVADO**, sem empty state «não há directos agora».
- **Prova:** `SD_02_diretos_tab`, `SD_13_diretos_scrolled`.

### D-A02 — Título «O meu direto» em cards de outros vendedores
- Cards de `agostinhomarina334` / `Ana Marques` usam título genérico «O meu direto».
- **Prova:** `SD_02_diretos_tab` (+ XML content-desc).

### D-A03 — Player GRAVADO sem vídeo perceptível
- Fundo cinza/branco; badge GRAVADO e UI OK; possível VOD em falta / falha de playback (não confirmado rede vs asset).
- Empty artigos OK («Sem artigos nesta live»).
- **Prova:** `SD_06_gravado_player`, `SD_03b_gravado_retry`.

### D-A04 — Overlay clickable full-screen na superfície Mensagens
- UI dump mostra `clickable=true` em `View` `[0,0][720,1456]` sem desc, a sobrepor a tab Notificações.
- Com stack sujo, taps na tab Notificações abriram chat/Detalhe por engano; com `force-stop` a tab funcionou.
- **Prova:** overlap log em sessão `SD_26`→`SD_27`; falhas intermédias `SD_09`/`SD_15`/`SD_17`/`SD_18`/`SD_21`.

### D-A05 — Sino sem content-desc de acessibilidade
- Sino Home bounds `[508,64][588,144]`, `content-desc` vazio — dificulta automação/a11y.
- Função OK (abre Notificações).
- **Prova:** `SD_30_home_for_bell`, `SD_31_bell_opens_notif`.

### D-A06 — Cards GRAVADO pouco discoverable no a11y
- Nó «GRAVADO / O meu direto» com `clickable=false`; só username/rating clickable.
- **Prova:** `SD_02_diretos_tab.xml`.

### D-A07 — Thread de chat com estado vazio/loading fraco
- Ao abrir conversa Ana por tap miss: ecrã quase branco, ponto minúsculo, «Escreve uma mensagem…» sem empty copy clara nem histórico.
- **Prova:** `SD_17_notificacoes_ok` (nome enganador — é chat, não notif).

---

## SKIP / FORA DE ÂMBITO

| ID | Motivo |
|---|---|
| Live studio / Novo Direto | Não iniciado de propósito (custo + risco). **NEED_JOAO** não pedido. |
| Empty inbox mensagens | Conta tem 3 threads. |
| Empty notificações | Conta tem 2 itens. |
| Stripe / pagamentos | Proibido nesta missão. |

---

## Checklist anti-live (fecho)

- [x] Nenhum directo criado/iniciado por este subagente
- [x] Players GRAVADO fechados (X) ou app force-stop no fim dos ensaios
- [x] Sem Stripe LIVE
