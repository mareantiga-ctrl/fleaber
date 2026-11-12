# Causas raiz — ZIP 244

1. **Portes 0 DPD:** quote early-return 0 por `p_delivery.shipping_modality=hand` sem exigir method hand.  
2. **Bundle cents NULL:** confirm-quote UPDATE sem GUC interno → guard JWT reverte cents para OLD NULL; RPC devolvia locals.  
3. **Expire queue:** attempts já `timed_out` sem cs_/pi_ enfileirados; Edge nunca claim/GC.  
4. **Pickup morto:** method `pickup` fora do ramo DPD pós-mitigação 234.  
5. **Notifs:** router default Home; templates concatenados; settle sem emit order_paid.  
6. **Back GRAVADO:** PopScope/task finish em vez de pop para Diretos.  
7. **Seek:** scrubber atrás de overlays / não ligado em VOD.  
8. **Gravados count:** Home omitia `cancelled` vs Hub/Profile.
