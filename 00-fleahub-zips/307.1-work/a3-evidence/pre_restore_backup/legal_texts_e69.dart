/// Textos legais e informativos (fonte da app; espelhar em website/).
///
/// Nota: revisão jurídica PT recomendada antes de produção Meta/Stripe.
class LegalTexts {
  LegalTexts._();

  static const updatedLabel = 'Última atualização: Agosto 2026';

  static const privacyTitle = 'Política de Privacidade';
  static const termsTitle = 'Termos e Condições';
  static const refundsTitle = 'Reembolsos e Disputas';
  static const faqTitle = 'Perguntas Frequentes';
  static const howItWorksTitle = 'Como funciona o Fleaber';
  static const aboutTitle = 'Sobre a Fleaber';
  static const cookiesTitle = 'Política de Cookies';
  static const dataDeletionTitle = 'Eliminação de conta e dados';

  static const publicPrivacyUrl = 'https://fleaber.pt/privacy.html';
  static const publicTermsUrl = 'https://fleaber.pt/terms.html';
  static const publicRefundsUrl = 'https://fleaber.pt/refunds.html';
  static const publicCookiesUrl = 'https://fleaber.pt/cookies.html';
  static const publicDataDeletionUrl = 'https://fleaber.pt/data-deletion.html';
  static const stripePrivacyUrl = 'https://stripe.com/privacy';
  static const metaPrivacyUrl = 'https://www.facebook.com/privacy/policy/';

  static const _entity =
      'Mare Antiga Unipessoal Lda\nNIF: 518775364\n'
      'Morada: Estrada Casal da Raposeira, Casa Agostinho, '
      '2600-817 São João dos Montes, Portugal';

  static const _contacts =
      'Suporte: geral@fleaber.pt · +351 937 475 638\n'
      'Legal / RGPD: legal@fleaber.pt (alternativo: mareantiga@gmail.com)\n'
      'Comercial: geral@fleaber.pt';

  static List<LegalSection> get privacy => [
        const LegalSection(
          title: 'Introdução',
          body:
              'A Fleaber respeita a privacidade dos utilizadores e trata dados pessoais '
              'em conformidade com o Regulamento (UE) 2016/679 (RGPD) e a legislação '
              'portuguesa aplicável.\n\n'
              'Este documento aplica-se à aplicação móvel Fleaber, ao website fleaber.pt '
              'e ao FleaHub (páginas públicas de vendedores).\n\n'
              'Versão pública: https://fleaber.pt/privacy.html',
        ),
        LegalSection(
          title: 'Responsável pelo tratamento',
          body:
              '$_entity\n\nEmail: geral@fleaber.pt\n'
              'Legal / RGPD: legal@fleaber.pt · mareantiga@gmail.com',
        ),
        const LegalSection(
          title: 'Dados que recolhemos',
          body:
              '• Identificação: nome, email, telefone, foto de perfil, handle público\n'
              '• Morada e dados de envio (nome do destinatário, morada, código postal, '
              'localidade, país, telefone de contacto)\n'
              '• Histórico de compras, vendas, reservas, propostas, gorjetas e mensagens\n'
              '• Dados de pagamento processados por terceiros (Stripe; e, quando activo, '
              'dados de MB WAY/IBAN introduzidos pelo vendedor para pagamento directo) — '
              'não guardamos números completos de cartão\n'
              '• Conteúdo de lives (vídeo via LiveKit/Mux)\n'
              '• Dados técnicos: IP, dispositivo, sistema operativo, logs de segurança, '
              'cookies/sessão no website e Hub\n'
              '• Preferências e notificações na app\n'
              '• Dados provenientes do Facebook/Meta quando utiliza login ou integrações '
              '(ver secção dedicada)',
        ),
        const LegalSection(
          title: 'Menores de idade',
          body:
              'A Fleaber destina-se a utilizadores com 18 ou mais anos. Não recolhemos '
              'intencionalmente dados de menores. Se tomar conhecimento de uma conta de '
              'menor, contacte legal@fleaber.pt para eliminação.',
        ),
        const LegalSection(
          title: 'Finalidades e base legal',
          body:
              'Utilizamos os dados para:\n'
              '• Criar e gerir a sua conta\n'
              '• Processar compras, vendas, reservas, propostas e gorjetas\n'
              '• Retenção de pagamentos (protecção ao comprador) e carteira\n'
              '• Onboarding e levantamentos Stripe Connect (KYC do vendedor)\n'
              '• Geração de etiquetas e cumprimento de envios com transportadoras\n'
              '• Chat entre comprador e vendedor\n'
              '• Prevenção de fraude, moderação e segurança\n'
              '• Suporte ao cliente e resolução de disputas\n'
              '• Cumprimento de obrigações legais e fiscais\n'
              '• Melhoria do serviço (analytics agregados)\n\n'
              'Bases legais: execução de contrato, interesse legítimo, '
              'consentimento (quando aplicável, ex. cookies não essenciais) e obrigação legal.',
        ),
        const LegalSection(
          title: 'Facebook / Meta',
          body:
              'Se iniciar sessão com Facebook ou ligar a sua conta Meta, recebemos '
              'identificadores e dados de perfil que a Meta nos disponibiliza conforme '
              'as permissões que autorizar.\n\n'
              'Se for vendedor e utilizar ferramentas Fleaber para ler comentários do seu '
              'Facebook Live (integrações tipo Project Spy / leitor de comentários), '
              'tratamos o conteúdo dos comentários e nomes públicos apenas para criar ou '
              'actualizar reservas e mensagens na Fleaber, sob instruções do vendedor e no '
              'âmbito do serviço.\n\n'
              'A Meta actua como responsável autónomo pelos dados na sua plataforma. '
              'Consulte também a Política de Privacidade da Meta: '
              'https://www.facebook.com/privacy/policy/\n\n'
              'Pode revogar permissões nas definições da Meta e/ou eliminar a conta Fleaber. '
              'Instruções de eliminação: https://fleaber.pt/data-deletion.html',
        ),
        const LegalSection(
          title: 'Pagamentos (Stripe e pagamento directo)',
          body:
              'Nas compras com «Seguro Fleaber» / pagamento na app, o processamento é '
              'feito pela Stripe. A Fleaber não armazena dados completos de cartão.\n\n'
              'A Stripe trata dados de pagamento e, nos levantamentos, dados de KYC do '
              'vendedor (identidade, conta bancária) conforme a Política de Privacidade '
              'da Stripe: https://stripe.com/privacy\n\n'
              'Quando o vendedor activa pagamentos externos (MB WAY / transferência), '
              'podem ser mostrados ao comprador o número MB WAY e/ou IBAN que o vendedor '
              'configurou. Estes dados são fornecidos pelo vendedor; a Fleaber não processa '
              'esse pagamento como prestador de serviços de pagamento e esse modo '
              'não inclui a Protecção Fleaber.',
        ),
        const LegalSection(
          title: 'Transportadoras (CTT, InPost, DPD, GLS e equivalentes)',
          body:
              'Para etiquetas e entregas, partilhamos com a transportadora escolhida '
              '(conforme integrações activas — CTT, InPost, DPD, GLS ou equivalente):\n'
              '• nome do destinatário\n'
              '• morada, código postal, localidade e país\n'
              '• telefone de contacto\n'
              '• referência / identificador da encomenda\n\n'
              'A partilha ocorre por necessidade contratual para cumprir o envio. '
              'A transportadora trata esses dados como responsável autónomo ou '
              'subcontratante conforme as suas próprias condições.\n\n'
              'A responsabilidade pelo envio correcto e atempado é do vendedor, salvo '
              'regras específicas de disputa na Fleaber.',
        ),
        const LegalSection(
          title: 'Subcontratantes e partilha',
          body:
              'Podemos partilhar dados apenas quando necessário com:\n'
              '• Processadores de pagamento (Stripe) — ver https://stripe.com/privacy\n'
              '• Infraestrutura cloud e base de dados (Supabase; dados preferencialmente '
              'na UE; se houver transferência internacional, aplicam-se salvaguardas '
              'adequadas, p.ex. cláusulas contratuais-tipo)\n'
              '• Streaming de vídeo (LiveKit, Mux)\n'
              '• Envio de SMS de verificação (ex.: BulkGate)\n'
              '• Facebook / Meta (login e integrações de comentários Live, quando usadas)\n'
              '• Transportadoras (CTT, InPost, DPD, GLS — conforme integrações activas)\n'
              '• Autoridades, quando exigido por lei\n\n'
              'Não vendemos os seus dados pessoais a terceiros.',
        ),
        const LegalSection(
          title: 'Cookies e tecnologias semelhantes',
          body:
              'No website e no FleaHub usamos cookies/sessão para autenticação, segurança '
              'e, quando activos, medição de desempenho. Detalhes: '
              'https://fleaber.pt/cookies.html',
        ),
        const LegalSection(
          title: 'Eliminar conta e dados',
          body:
              'Pode pedir a eliminação da conta e dos dados pessoais:\n'
              '• na app (Perfil → Definições → Eliminar conta, quando disponível), ou\n'
              '• por email a geral@fleaber.pt / legal@fleaber.pt\n\n'
              'Apagamos ou anonimizamos dados sob reserva de conservação legal '
              '(facturação, disputas, prevenção de fraude) pelos prazos desta política.\n\n'
              'Página dedicada (Meta / pedidos de eliminação): '
              'https://fleaber.pt/data-deletion.html',
        ),
        const LegalSection(
          title: 'Conservação',
          body:
              'Conservamos os dados enquanto a conta estiver activa e pelo tempo '
              'necessário para obrigações legais, contabilidade e resolução de disputas '
              '(normalmente até 5 anos após a última transacção relevante, salvo prazo '
              'legal superior).',
        ),
        const LegalSection(
          title: 'Os seus direitos',
          body:
              'Pode solicitar acesso, rectificação, apagamento, limitação, portabilidade '
              'ou oposição ao tratamento, contactando legal@fleaber.pt ou geral@fleaber.pt.\n\n'
              'Tem o direito de apresentar reclamação à Comissão Nacional de Protecção '
              'de Dados (CNPD): www.cnpd.pt',
        ),
        const LegalSection(
          title: 'Segurança',
          body:
              'Aplicamos medidas técnicas e organizativas adequadas (encriptação em trânsito, '
              'controlo de acessos, políticas de segurança na base de dados). '
              'Nenhum sistema é 100% seguro — reporte incidentes a geral@fleaber.pt.',
        ),
      ];

  static List<LegalSection> get terms => [
        const LegalSection(
          title: '1. A plataforma',
          body:
              'A Fleaber é um marketplace ao vivo operado em Portugal, que permite a compra '
              'e venda de artigos entre utilizadores registados, incluindo vendas em directo '
              '(live shopping) e listagens no marketplace.\n\n'
              'A Fleaber (Mare Antiga Unipessoal Lda) não é a vendedora dos produtos nem o '
              '«merchant of record» das vendas entre utilizadores. Actua como intermediária '
              'tecnológica: disponibiliza a app, reservas, chat, pagamentos protegidos '
              '(quando escolhidos), carteira e mediação de disputas, no espírito de '
              'plataformas de segunda mão como o Vinted.\n\n'
              'O contrato de compra e venda é celebrado entre comprador e vendedor.',
        ),
        const LegalSection(
          title: '2. Elegibilidade e conta',
          body:
              '• Utilização reservada a maiores de 18 anos\n'
              '• Conta pessoal e intransmissível\n'
              '• Deve fornecer dados verdadeiros; podemos solicitar verificação de email '
              'ou telefone\n'
              '• Reservamo-nos o direito de suspender contas por violação destes termos '
              'ou fraude',
        ),
        const LegalSection(
          title: '3. Compras, reservas e propostas',
          body:
              '• Durante lives, o comprador pode reservar artigos do catálogo da live\n'
              '• No marketplace e no chat, pode negociar propostas de preço (validade '
              'típica 48 h)\n'
              '• Conjuntos de artigos podem beneficiar de descontos definidos pelo vendedor\n'
              '• Cada transacção fica registada com identificadores de encomenda e, quando '
              'aplicável, da live\n'
              '• O pagamento efectua-se pelos métodos disponibilizados na app: pagamento '
              'protegido via Stripe («Seguro Fleaber» / pagamento na app) e, quando o '
              'vendedor o activar, MB WAY ou transferência directa ao vendedor (sem '
              'Protecção Fleaber). Fluxos de teste ou sandbox não alteram estes Termos '
              'em produção.',
        ),
        const LegalSection(
          title: '4. Taxa de Protecção Fleaber',
          body:
              'Nas compras com protecção activa, o comprador paga, além do artigo e portes:\n'
              '• Taxa de Protecção: 0,65 € + 5% sobre (valor do artigo + portes de envio)\n\n'
              'Esta taxa financia a protecção ao comprador, suporte e funcionamento da '
              'plataforma. O vendedor não paga comissão separada além desta estrutura.\n\n'
              'Exemplo: artigo 15 €, sem portes → taxa ≈ 0,65 + 0,75 = 1,40 €.\n\n'
              'Compras por pagamento directo (MB WAY/transferência) não incluem esta taxa '
              'nem a protecção associada.',
        ),
        const LegalSection(
          title: '5. Pagamentos, retenção (escrow) e Stripe Connect',
          body:
              'Pagamento protegido (Stripe): o valor pago pelo comprador é processado pela '
              'Stripe e fica retido no ecossistema Fleaber/Stripe (saldo retido / ainda não '
              'disponível na carteira do vendedor) enquanto a encomenda segue o ciclo '
              '(pago → enviado → concluído).\n\n'
              'Libertação do saldo para a carteira Fleaber do vendedor (compras protegidas):\n'
              '• após a encomenda estar «concluído» (ex.: comprador confirma a recepção), '
              'quando o comprador deixa uma avaliação positiva (≥ 4 estrelas); ou\n'
              '• se, 48 horas após a encomenda ficar «concluído» e sem disputa activa, '
              'a plataforma gerar avaliação automática positiva — o que também desencadeia '
              'a libertação do saldo.\n'
              'Confirmar só a recepção marca a encomenda como concluída; o crédito na '
              'carteira segue as regras de avaliação / auto-avaliação acima. Em alguns '
              'fluxos de disputa resolvida a favor do fecho da venda, a libertação pode '
              'ocorrer no fecho da disputa.\n\n'
              'Carteira e levantamentos: o saldo disponível pode ser levantado via '
              'Stripe Connect Express. O vendedor deve completar o onboarding Connect '
              '(verificação de identidade / KYC e conta bancária) antes de um levantamento '
              'bem-sucedido. Sem KYC completo, o levantamento é recusado até a configuração '
              'estar concluída na Stripe.\n\n'
              'Política de privacidade da Stripe: https://stripe.com/privacy\n\n'
              'Pagamento directo (MB WAY / transferência): o comprador paga fora do '
              'processamento Stripe da Fleaber; a plataforma não retém esse valor na '
              'carteira de protecção nem oferece a Protecção Fleaber.',
        ),
        const LegalSection(
          title: '6. Envio e modo de férias',
          body:
              '• O vendedor envia no prazo máximo de 5 dias úteis após confirmação do pagamento\n'
              '• A Fleaber pode disponibilizar etiquetas via parceiros logísticos (CTT, '
              'InPost, DPD, GLS ou equivalentes)\n'
              '• O vendedor é responsável por embalar correctamente, escolher o serviço e '
              'cumprir prazos; a Fleaber não é transportadora\n'
              '• Extravio, atraso ou dano em trânsito: use o tracking da transportadora e, '
              'se aplicável, abra disputa na Fleaber com provas\n'
              '• O vendedor pode activar «modo de férias» — os artigos permanecem visíveis '
              'com aviso; recomendamos não aceitar novas encomendas durante esse período',
        ),
        const LegalSection(
          title: '7. Gorjetas em live',
          body:
              'Compradores podem enviar gorjetas durante lives. O valor é creditado ao '
              'vendedor após dedução de taxas de processamento de pagamento (aprox. '
              '2,9% + 0,40 €, conforme Stripe). As gorjetas não substituem o pagamento '
              'de artigos reservados.',
        ),
        const LegalSection(
          title: '8. Disputas Fleaber e chargebacks Stripe',
          body:
              'Disputas Fleaber: ver documento «Reembolsos e Disputas». Em resumo, o '
              'comprador tem 48 h após entrega para reclamar no âmbito da Protecção '
              'Fleaber; a Fleaber pode reter fundos e decidir reembolso total, parcial '
              'ou libertação ao vendedor.\n\n'
              'Cancelamento antes do envio (compra protegida): o comprador pode pedir '
              'anulação até à expedição; se aceite, o valor retido não é libertado ao '
              'vendedor e a Fleaber inicia automaticamente o reembolso Stripe para o '
              'método de pagamento original (ver «Reembolsos e Disputas»).\n\n'
              'Chargebacks / disputas do cartão junto da Stripe ou do banco do comprador '
              'são processos distintos. A Fleaber pode suspender saldos, pedir provas e '
              'cooperar com a Stripe. Um chargeback não substitui automaticamente o '
              'fluxo de disputa da app, e vice-versa.',
        ),
        const LegalSection(
          title: '9. Direito de retratação (C2C)',
          body:
              'A Fleaber é sobretudo um marketplace entre particulares (C2C). O direito '
              'de retratação de 14 dias típico de compras B2C à distância pode não se '
              'aplicar da mesma forma. Sem prejuízo, a Protecção Fleaber e o processo de '
              'disputa da app aplicam-se às compras protegidas conforme estes Termos e '
              'a política de reembolsos.',
        ),
        const LegalSection(
          title: '10. Conteúdo proibido',
          body:
              'É proibido: produtos ilegais, armas, drogas, falsificações, conteúdo de ódio, '
              'burlas, spam, manipulação de avaliações ou uso da plataforma fora do seu '
              'fim comercial.',
        ),
        const LegalSection(
          title: '11. Limitação de responsabilidade',
          body:
              'A Fleaber não garante a qualidade, autenticidade ou legalidade dos artigos '
              'vendidos pelos utilizadores. Não somos parte do contrato de compra e venda '
              'entre utilizadores, excepto nos mecanismos de protecção e mediação previstos '
              'nestes termos.\n\n'
              'O serviço é prestado «tal como está»; não nos responsabilizamos por '
              'interrupções de live, atrasos de transportadoras ou falhas de terceiros, '
              'dentro dos limites legais.',
        ),
        LegalSection(
          title: '12. Contacto e reclamações',
          body:
              '$_contacts\n\n'
              'Livro de Reclamações electrónico: www.livroreclamacoes.pt',
        ),
      ];

  static List<LegalSection> get refunds => [
        const LegalSection(
          title: 'Protecção ao comprador',
          body:
              'Quando paga na Fleaber com Protecção activa (Stripe / Seguro Fleaber), o '
              'valor fica retido no ecossistema Fleaber/Stripe durante o ciclo da '
              'encomenda.\n\n'
              'O comprador deve confirmar a recepção (encomenda «concluído») ou reportar '
              'problema / abrir disputa nos prazos da app. O saldo do vendedor só fica '
              'disponível na carteira Fleaber após avaliação positiva do comprador '
              '(≥ 4 estrelas) ou após a avaliação automática gerada 48 horas depois de '
              '«concluído» sem disputa activa.\n\n'
              'Compras por MB WAY / transferência directa ao vendedor não incluem esta '
              'protecção: a Fleaber não processa nem retém esse pagamento.',
        ),
        const LegalSection(
          title: 'Cancelamento e reembolso (antes do envio)',
          body:
              'Até à expedição («enviado»), o comprador pode pedir cancelamento na app. '
              'O vendedor confirma se ainda não enviou. Após «enviado», use disputa / '
              'devolução — não o cancelamento simples.\n\n'
              'A) Compra com Protecção Fleaber (Stripe) já paga\n'
              '• A encomenda é anulada e o artigo pode voltar ao marketplace.\n'
              '• O valor retido não é libertado para a carteira do vendedor.\n'
              '• Ao aceitar o cancelamento (ou anular a venda), a Fleaber inicia '
              'automaticamente o reembolso Stripe para o método de pagamento '
              'original do comprador.\n'
              '• Prazo típico de disponibilidade no cartão: até 10 dias úteis após o '
              'início do reembolso, sujeito ao banco emissor.\n'
              '• Se o crédito não aparecer, contacte geral@fleaber.pt com o ID da '
              'encomenda.\n\n'
              'B) Pagamento directo (MB WAY / transferência) — ainda sem confirmação '
              'do vendedor\n'
              '• O «Já paguei» / prova na app é informativo; o dinheiro saiu da conta '
              'do comprador fora da Fleaber.\n'
              '• A Fleaber não pode reverter MB WAY nem transferências bancárias.\n'
              '• Se a reserva caducar ou for cancelada e já tiver pago, combine a '
              'devolução directamente com o vendedor (ou com o seu banco).\n\n'
              'C) Pagamento directo já confirmado pelo vendedor («pago») e depois anulado\n'
              '• A Fleaber anula a encomenda na plataforma, mas não move o dinheiro '
              'bancário.\n'
              '• O reembolso é obrigação do vendedor perante o comprador, combinado no '
              'chat; a Fleaber pode mediár a conversa, sem garantia de prazo bancário.',
        ),
        const LegalSection(
          title: 'Quando pode pedir reembolso (após entrega)',
          body:
              '• Artigo não recebido no prazo razoável\n'
              '• Artigo significativamente diferente da descrição ou da live\n'
              '• Artigo danificado ou defeituoso\n'
              '• Envio em falta ou erro manifesto do vendedor\n\n'
              'Abra a disputa na encomenda dentro de 48 h após a entrega '
              '(apenas compras com Protecção Fleaber).',
        ),
        const LegalSection(
          title: 'Processo de disputa (Fleaber)',
          body:
              '1. Comprador abre disputa → pagamento suspenso na plataforma\n'
              '2. Vendedor e comprador podem enviar provas (fotos, chat, tracking)\n'
              '3. Vendedor pode propor compensação parcial ou reembolso\n'
              '4. Sem acordo, a Fleaber analisa e decide (reembolso total, parcial ou '
              'libertação)\n'
              '5. Decisão vinculativa para efeitos da plataforma e movimentação de saldo',
        ),
        const LegalSection(
          title: 'Chargebacks bancários / Stripe',
          body:
              'Se o comprador abrir uma contestação junto do banco ou da Stripe '
              '(chargeback), esse processo corre em paralelo. A Fleaber pode reter ou '
              'ajustar saldos e pedir as mesmas provas. O resultado de um chargeback pode '
              'diferir da decisão da disputa Fleaber.',
        ),
        const LegalSection(
          title: 'Portes, transportadoras e devoluções',
          body:
              'Por norma, o comprador paga os portes de envio inicial.\n'
              'Se a disputa for por culpa do vendedor, este pode ser responsabilizado pelos '
              'custos de envio ou devolução.\n\n'
              'Em caso de extravio ou atraso, use o tracking da transportadora (CTT, '
              'InPost, DPD, GLS, etc.) e anexe-o à disputa.\n\n'
              'Em devoluções aprovadas, siga as instruções na app (etiqueta ou morada '
              'indicada). O reembolso só é processado após validação, quando aplicável.',
        ),
        const LegalSection(
          title: 'Prazos importantes',
          body:
              '• 48 h — comprador reportar problema após entrega (Protecção Fleaber)\n'
              '• 5 dias úteis — vendedor enviar após pagamento confirmado\n'
              '• Até expedição — pedido de cancelamento negociado na app\n'
              '• Até 10 dias úteis — disponibilidade típica do reembolso protegido no '
              'cartão após processamento (sujeito ao banco)\n'
              '• 48 h — propostas de preço expiram se não forem aceites (quando aplicável)',
        ),
        const LegalSection(
          title: 'Fraude',
          body:
              'Tentativas de fraude podem resultar em suspensão imediata, bloqueio de saldo, '
              'banimento permanente e comunicação às autoridades quando legalmente exigido.',
        ),
        LegalSection(
          title: 'Apoio',
          body: _contacts,
        ),
      ];

  static List<LegalSection> get cookies => [
        const LegalSection(
          title: 'O que são cookies',
          body:
              'Cookies e tecnologias semelhantes (armazenamento local, sessão) permitem '
              'lembrar preferências, manter a sessão iniciada e compreender como o site '
              'é usado.',
        ),
        const LegalSection(
          title: 'Que cookies usamos',
          body:
              '• Essenciais / sessão: autenticação, segurança, funcionamento do Hub e do '
              'website (necessários ao serviço)\n'
              '• Preferências: idioma ou opções básicas, quando aplicável\n'
              '• Analytics / desempenho: medição agregada de tráfego e erros, quando '
              'activos (podem incluir ferramentas do tipo analytics web ou Firebase, '
              'conforme a build)\n\n'
              'Não usamos cookies de publicidade de terceiros para remarketing sem '
              'informação adicional nesta política.',
        ),
        const LegalSection(
          title: 'Gestão',
          body:
              'Pode bloquear ou apagar cookies nas definições do browser. Se bloquear '
              'cookies essenciais, o login ou o Hub podem deixar de funcionar.\n\n'
              'Contacto: legal@fleaber.pt · geral@fleaber.pt',
        ),
      ];

  static List<LegalSection> get dataDeletion => [
        const LegalSection(
          title: 'Como pedir a eliminação',
          body:
              '1. Na app Fleaber: Perfil → Definições → Eliminar conta (quando disponível '
              'na sua versão)\n'
              '2. Ou envie email a geral@fleaber.pt ou legal@fleaber.pt com o assunto '
              '«Eliminar conta» e o email da conta Fleaber\n\n'
              'Pedidos relacionados com dados obtidos via Facebook/Meta podem usar os '
              'mesmos canais. Página pública: https://fleaber.pt/data-deletion.html',
        ),
        const LegalSection(
          title: 'O que acontece a seguir',
          body:
              'Confirmamos a identidade do pedido e procedemos ao apagamento ou '
              'anonimização dos dados pessoais da conta, sob reserva de conservação '
              'legal (facturação, disputas abertas, prevenção de fraude e obrigações '
              'fiscais) pelo prazo da Política de Privacidade.\n\n'
              'Dados já partilhados com transportadoras, Stripe ou Meta podem continuar '
              'sob as políticas desses responsáveis — pode também exercer direitos '
              'directamente junto deles.',
        ),
        LegalSection(
          title: 'Contacto',
          body: _contacts,
        ),
      ];

  static List<LegalSection> get faq => [
        const LegalSection(
          title: 'O que é a Fleaber?',
          body:
              'Marketplace ao vivo para Portugal: compra e vende em directo ou no catálogo, '
              'com reservas registadas, chat, pagamentos protegidos e carteira — pensado '
              'para quem já vende no Facebook Live e quer menos caos nos comentários.',
        ),
        const LegalSection(
          title: 'A app já está disponível?',
          body:
              'A Fleaber está disponível para utilizadores em Portugal. Novidades sobre '
              'lojas oficiais (App Store e Google Play) e funcionalidades são anunciadas '
              'no website fleaber.pt e nas redes oficiais.',
        ),
        const LegalSection(
          title: 'Quanto custa usar a Fleaber?',
          body:
              'Registo gratuito. O comprador paga a Taxa de Protecção (0,65 € + 5% sobre '
              'artigo + portes) em compras com protecção activa. O vendedor não paga '
              'comissão adicional à plataforma.',
        ),
        const LegalSection(
          title: 'Como funcionam os pagamentos?',
          body:
              'Pode pagar com Seguro Fleaber (Stripe na app) — o valor fica retido; o '
              'vendedor vê o saldo disponível na carteira após avaliação positiva '
              '(≥ 4★) ou auto-avaliação 48 h após a encomenda concluída. Se o vendedor '
              'activar pagamentos externos, pode usar MB WAY/transferência directa '
              '(sem protecção Fleaber). Levantamentos via Stripe Connect após KYC.',
        ),
        const LegalSection(
          title: 'Posso vender só no Facebook e usar a Fleaber como carrinho?',
          body:
              'Alguns vendedores usam Facebook Live em paralelo com a Fleaber. O ideal é '
              'transmitir na Fleaber para ter reservas e protecção integradas. Integrações '
              'de comentários Facebook existem para ajudar a captar reservas; consulte a '
              'Política de Privacidade (secção Meta).',
        ),
        const LegalSection(
          title: 'O que são propostas de preço?',
          body:
              'Como no Vinted: o comprador propõe um valor; o vendedor aceita, recusa ou '
              'contra-propõe. Propostas expiram ao fim de 48 horas se não forem respondidas.',
        ),
        const LegalSection(
          title: 'O que são descontos em conjuntos?',
          body:
              'O vendedor pode criar um conjunto de artigos com desconto automático '
              '(ex.: 2, 3 ou 5 peças). O comprador vê o preço total e pode comprar ou '
              'enviar proposta no chat.',
        ),
        const LegalSection(
          title: 'O que é o modo de férias?',
          body:
              'O vendedor activa nas definições para avisar compradores que está ausente. '
              'Os artigos mostram um aviso; recomendamos não enviar encomendas nesse período.',
        ),
        const LegalSection(
          title: 'Gorjetas nas lives',
          body:
              'Pode enviar gorjetas durante um directo. São opcionais e separadas da compra '
              'de artigos. Aplicam-se taxas de processamento de pagamento.',
        ),
        const LegalSection(
          title: 'Como abro uma disputa?',
          body:
              'Na encomenda, dentro de 48 h após marcar como entregue. Descreva o problema '
              'e anexe provas. O pagamento fica suspenso até resolução.',
        ),
        const LegalSection(
          title: 'Que produtos posso vender?',
          body:
              'Artigos legais em categorias permitidas (moda, casa, colecionáveis, etc.). '
              'Proibidos: ilegal, armas, drogas, falsificações e conteúdo ofensivo.',
        ),
        const LegalSection(
          title: 'Como elimino a minha conta?',
          body:
              'Perfil → Definições → Eliminar conta (quando disponível), ou email a '
              'geral@fleaber.pt. Instruções: https://fleaber.pt/data-deletion.html',
        ),
        const LegalSection(
          title: 'Os meus dados estão seguros?',
          body:
              'Cumprimos o RGPD. Pagamentos protegidos são processados por Stripe; não '
              'guardamos dados completos de cartão. Consulte a Política de Privacidade.',
        ),
        LegalSection(
          title: 'Como contacto o suporte?',
          body: _contacts,
        ),
      ];

  static List<LegalSection> get howItWorks => [
        const LegalSection(
          title: 'Para compradores',
          body:
              '1. Segue vendedores e entra nas lives ou explora o marketplace\n'
              '2. Reserva ou compra um artigo; negocia proposta no chat se quiser\n'
              '3. Paga na app (protegido) ou por MB WAY/transferência se o vendedor oferecer\n'
              '4. Acompanha o envio e confirma a recepção\n'
              '5. Se houver problema numa compra protegida, abre disputa em 48 h após entrega',
        ),
        const LegalSection(
          title: 'Para vendedores',
          body:
              '1. Cria conta e completa perfil (verificação email/telefone recomendada)\n'
              '2. Publica artigos no marketplace e/ou prepara catálogo para a live\n'
              '3. Faz live na Arena ou vende fora do directo\n'
              '4. Recebe reservas e encomendas no chat — envia em até 5 dias úteis\n'
              '5. Completa Stripe Connect (KYC) para levantar o saldo da carteira',
        ),
        const LegalSection(
          title: 'Lives e replay',
          body:
              'O vendedor transmite em portrait; os espectadores vêem o stream em tempo real. '
              'Após o directo, o replay pode ficar disponível para ver e, conforme '
              'definições, comprar artigos.',
        ),
        const LegalSection(
          title: 'Confiança',
          body:
              'Avaliações, chat oficial, histórico de reservas com hora, protecção ao '
              'comprador e equipa de moderação/disputas tornam a experiência mais '
              'previsível do que vender só por comentários no Facebook.',
        ),
      ];

  static List<LegalSection> get about => [
        const LegalSection(
          title: 'Fleaber — Marketplace ao Vivo',
          body:
              'O sítio onde os directos acontecem com pagamentos a sério.\n\n'
              'Combinamos o que as vendedoras portuguesas já fazem no Facebook Live — '
              'mostrar, reservar, conversar — com encomendas, carteira e protecção ao '
              'comprador, no espírito do Vinted.\n\n'
              'Público inicial: vendedoras e compradoras em Portugal (roupa, bijuteria, '
              'casa e mais).',
        ),
        LegalSection(
          title: 'Operador',
          body: _entity,
        ),
        LegalSection(
          title: 'Contactos',
          body: _contacts,
        ),
        const LegalSection(
          title: 'Reclamações',
          body:
              'Para litígios de consumo pode usar o Livro de Reclamações: '
              'www.livroreclamacoes.pt\n'
              'Apoio prévio: geral@fleaber.pt',
        ),
      ];
}

class LegalSection {
  const LegalSection({required this.title, required this.body});

  final String title;
  final String body;
}
