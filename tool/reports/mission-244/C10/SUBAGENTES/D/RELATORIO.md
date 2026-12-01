# Mission 243 C10 — Subagente D — Relatório

**Âmbito:** Diretos / Mensagens / Notificações  
**Device:** TCL `JRK7AINR9DIJEQ8P` · APK `1.0.0+2047`  
**ADB:** `C:\Users\Casa\android-sdk\platform-tools\adb.exe`  
**Data:** 2026-11-12  
**Modo:** cego (sem ler 239–242) · sem alterações de código · sem Stripe LIVE · sem iniciar directo  
**Provas:** `tool/reports/243-c10-cego/SUBAGENTES/D/PROVAS/` (prefixo `SD_`)  
**NEED_JOAO:** não — studio/live não foi necessário

---

## Resumo executivo

| Superfície | Resultado | Nota curta |
|---|---|---|
| Home → tab Diretos | PASS c/ avisos | Lista abre; só GRAVADO sob «A decorrer agora» |
| Abrir GRAVADO | PASS c/ avisos | Player abre; vídeo cinza; sem artigos; chat placeholder |
| Fechar GRAVADO (X) | PASS | Volta à Home Diretos |
| Back hardware no GRAVADO | FAIL | Sai para launcher Android |
| Mensagens (inbox) | PASS | 3 threads; sem ecrã de erro |
| Tab Notificações | PASS c/ falhas de conteúdo | Abre (após estado limpo); textos concatenados |
| Sino Home → Notificações | PASS | Abre tab Notificações com `initialTab` |
| Tap numa notificação | FAIL destino | Volta à Home Diretos em vez de Encomendas/artigo |
| Empty states | Parcial | Notificações *não* vazias; GRAVADO sem artigos OK; live «agora» sem empty dedicado |
| Live studio | SKIP | Não pedido / não seguro iniciar |

---

## 1. Home — tab Diretos

**Passos:** launch app → Início → tab **Diretos**.

**Visto:**
- Pesquisa «Procurar vendedora…»
- Secção **«A decorrer agora»**
- Grelha 2×2 (e scroll) de cards com badge **GRAVADO**
- Títulos visíveis: «O meu direto» + vendedor (`agostinhomarina334`, `Ana Marques`, …) e estrela `5.0`
- Sino no header com **ponto vermelho** (não lidas)
- FAB «Fleaber criar» (não tocado — evitar studio/live)

**Provas:** `SD_01_home_launch` (Marketplace por defeito no 1.º launch), `SD_02_diretos_tab`, `SD_13_diretos_scrolled`, `SD_25_fresh_home`, `SD_30_home_for_bell`

**Observações:**
- Não havia card **AO VIVO** nesta sessão — só GRAVADO.
- O título de secção «A decorrer agora» com conteúdo só gravado é semanticamente incorrecto (ver FALHAS).
- Texto do card «O meu direto» aparece para lives de outros vendedores (ver FALHAS).
- Cards GRAVADO: `clickable=false` no content-desc principal; abrir exige tap na área da imagem (username/rating são clickable).

---

## 2. Abrir um GRAVADO (sem iniciar live)

**Passos:** tap centro da imagem do 1.º card (`agostinhomarina334`).

**Visto no player:**
- Badge **GRAVADO**
- Contagem de «viewers» (1→2 entre aberturas)
- Botão **Seguir**
- Sidebar: partilhar, €, **Saco da live**, coração, chat
- Overlay: **«Chat da gravação…»**
- Empty produtos: **«Sem artigos nesta live»**
- Fundo de vídeo **cinza/branco** (sem imagem de gravação perceptível)

**Fecho:**
- **X** (topo direito) → regressa a Diretos (`SD_07_after_close_x`) — OK
- **Back** hardware num ensaio anterior → **launcher** (`SD_04_back_from_gravado`) — FAIL

**Provas:** `SD_03b_gravado_retry`, `SD_06_gravado_player`, `SD_07_after_close_x`, `SD_04_back_from_gravado`

---

## 3. Mensagens — inbox

**Passos:** bottom nav **Mensagens**.

**Visto:**
- Tabs topo: **Mensagens** | **Notificações**
- 3 conversas:
  1. Ana Marques · `TESTE-C3-239-C sku-qty1` · 15:44
  2. Ana Marques · `TESTE-C3-239-C sku-main` · 12:57
  3. Mariana Soares · Conjunto de Panelas Lagostina… · 08:05
- Bottom nav nesta superfície: Início / Mensagens / **Vender** / Perfil (label «Vender» vs «Fleaber criar» na Home)
- Inbox **não** vazia — empty state de mensagens **não** observado nesta conta

**Provas:** `SD_08_mensagens`, `SD_14_mensagens_reentry`, `SD_19_msg_confirm`, `SD_26_inbox`

**Nota de navegação:** com stack «sujo», taps na tab Notificações por vezes abriram chat/produto (overlay clickable full-screen `[0,0][720,1456]` sem desc). Com `force-stop` + caminho limpo, a tab respondeu (`SD_27`).

---

## 4. Notificações

### 4.1 Tab Notificações (via Mensagens)

**Visto:**
- Tab **Notificações** seleccionada
- 2 itens, texto idêntico (timestamps 15:19 e 12:57):

> Ana Marques gostou do seu artigo: Tens uma encomenda pendente. Abre Encomendas e Compras para pagar ou cancelar.

- Sem ecrã de erro / hint RLS visível
- Empty «Ainda não tens notificações» **não** aplicável (há itens)

**Provas:** `SD_27_notif_result`, `SD_31_bell_opens_notif`

### 4.2 Sino na Home

- Hit-target do sino: bounds ≈ `[508,64][588,144]` (sem content-desc)
- Tap → ListaConversas com **Notificações** já seleccionada — PASS  
**Prova:** `SD_31_bell_opens_notif`

### 4.3 Tap na notificação

- Tap no 1.º item → destino = **Home Diretos** (não Encomendas / não artigo)  
**Prova:** `SD_29_notif_tap_dest`  
Texto da notificação pede «Abre Encomendas e Compras…» mas a navegação não cumpre.

---

## 5. Empty states / erros documentados

| Estado | Onde | Resultado |
|---|---|---|
| Sem artigos na gravação | Player GRAVADO | Texto «Sem artigos nesta live» — OK |
| Chat da gravação | Player GRAVADO | Placeholder «Chat da gravação…» (sem histórico visível) |
| Sem lives a decorrer | Home Diretos | **Não** há empty «não há directos agora»; mostram-se GRAVADO sob «A decorrer agora» |
| Inbox mensagens vazia | Mensagens | Não observado (3 threads) |
| Notificações vazias | Notificações | Não observado (2 itens) |
| Thread chat quase vazio / loading | Chat Ana (tap miss) | `SD_17` — ecrã branco + input «Escreve uma mensagem…» (estado fraco) |
| Erro explícito (banner/red screen) | Todas as superfícies D | Não visto |

---

## 6. O que não foi feito (de propósito)

- Não tocar em **Fleaber criar** / studio / «Novo Direto»
- Não Stripe LIVE / pagamentos
- Não alterações de código / APK / Hub
- Não ler relatórios/ZIPs 239–242

**NEED_JOAO:** não necessário nesta ronda.

---

## 7. Índice de provas (principais)

| Ficheiro | Conteúdo |
|---|---|
| `SD_02_diretos_tab` | Home Diretos + GRAVADO |
| `SD_06_gravado_player` | Player GRAVADO + empty artigos |
| `SD_07_after_close_x` | Fecho X → Diretos |
| `SD_04_back_from_gravado` | Back → launcher |
| `SD_08_mensagens` / `SD_26_inbox` | Inbox |
| `SD_27_notif_result` | Tab Notificações |
| `SD_29_notif_tap_dest` | Destino errado do tap |
| `SD_31_bell_opens_notif` | Sino → Notificações |

Cada prova tem `.png` + `_sm.png` + `.xml` (salvo falhas pontuais de dump: `SD_05`, `SD_12`, `SD_14` xml em falta).
