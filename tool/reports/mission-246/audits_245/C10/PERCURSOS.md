# Percursos executados — Missão 245 C10

## Android (TCL / APK 2048)
1. Home Diretos — GRAVADO cards; header «Fleaber / Notificações»
2. Marketplace — pesquisa Lagostina; detalhe Frigideiras 82,91 €; stock 1
3. Checkout sheet — casa 8,99 / Pickup 4,99 / mão 0,00; morada Rua QA 10
4. Pickup — escolha City Lockers Chiado; Confirmar → invalid_shipping_method (silencioso)
5. Mão — Confirmar → Stripe TEST cs_test_… abre; fechar sem pagar
6. Pós-abort — «Reserva a aguardar confirmação» + Pedido de Reserva 87,71 €
7. Back pós-Stripe → launcher; reentrada monkey OK
8. Perfil — Definições conta (morada); Favoritos vazio; Encomendas Comprado
9. Mensagens/Notificações — duplicados «Reserva a aguardar pagamento»; tap → Encomendas
10. Criar sheet — Novo Anúncio / Novo Direto
11. GRAVADO open + Back → Home (in-app)
12. Chat Mariana — Cancelar encomenda → «Já existe um pedido de cancelamento pendente»

## Hub (Chrome / 244.2)
1. version.json + manifest OK; stripe-success.html 404
2. hub.html — «Não foi possível carregar o FleaHub» (msg FTP)
3. fleahub/ — carrega; Diretos/Marketplace vazios («Ainda não há…»)
4. Encomendas Comprado — só TESTE-C3 cancelados; sem Lagostina 71,53/87,71
5. Saldo — 0,00 €; Completar verificação
6. #/marketplace — 404 «Esta página não existe»

## Não testado / parcial
- Registo completo, recuperação password (ecrã login), logout/relogin
- Publicação/edição anúncio real
- Conjuntos/bundle checkout
- Entrega casa Confirmar (evitar 2.ª reserva)
- Stripe Connect onboarding completo
- Live AO VIVO (só GRAVADO)
- Sessão expirada forçada
