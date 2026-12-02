# Subagente A — Registo / login / perfis / recuperação

**Missão 243-C10** · APK 2047 · Hub 237 · Blind

## Resultados

| ID | Item | Resultado | Prova |
|----|------|-----------|-------|
| A-01 | Sessão autenticada no launch | **PASS_REAL** | Home sem login |
| A-02 | Perfil conta própria | **PASS_REAL** | `SA_11_perfil*` — `geral+c3a199220437` · Email verificado · Modo pessoal |
| A-03 | Favoritos no Perfil | **PASS_REAL** | Secção «Compras e atividade» · Favoritos |
| A-04 | Encomendas e Compras no Perfil | **PASS_REAL** | Entrada visível (`SA_11*`) — **regressão 234 F-002 corrigida neste build** (nota cega: observado agora) |
| A-05 | Definições de conta | **PASS** (entrada) | Conta pessoal / Definições |
| A-06 | `/forgotPassword` no código | **PASS** (mapa) | NOT_TESTED UI |
| A-07 | Logout / registo | **NOT_TESTED** | — |
| A-08 | Hitbox Perfil estreita | **AVISO** | Bounds ~51px; taps fiáveis só com centro exacto / sessão limpa |

## NEED_JOAO

Opcional para recuperação de password / logout; Perfil já capturado por ADB.
