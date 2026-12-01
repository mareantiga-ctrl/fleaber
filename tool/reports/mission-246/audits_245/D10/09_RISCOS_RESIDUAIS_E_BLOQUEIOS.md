# Riscos residuais e bloqueios

## Bloqueios desta missão

| ID | Bloqueio | Impacto na auditoria |
|----|----------|----------------------|
| BLK-MCP-PROD | MCP Supabase sem projecto PROD | Contornado CredMan RO |
| BLK-NO-LIVE | Stripe LIVE / DPD comercial proibidos | Sem prova de charge/expedição real |
| BLK-NO-MUTATE | Sem migrations/config PROD | Sem validação pós-fix |
| BLK-NO-APK-FILE | Artefacto APK 2048 ausente no workspace | UI Android não exercitada |
| BLK-NO-QA-LOGIN | Sem sessão QA E2E completa | Sem IDOR autenticado end-to-end |

## Riscos residuais

- Writer desconhecido dos holds zombi pode continuar a gerar F004.  
- Env Edge DPD/Stripe não lido directamente (evitar expor secrets) — dualismo F005 pode estar «ligado» em runtime.  
- Concurrent QA durante a auditoria (attempt processing) pode poluir observações pontuais.  
- Meta/PS Face parser e Amazon importer: cobertura baixa.
