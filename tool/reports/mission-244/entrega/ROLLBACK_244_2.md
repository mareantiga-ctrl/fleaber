# Rollback 244.2 Hub

1. Restaurar pasta FTP a partir de:
   `00-fleahub-zips/_backup_ftp_pre_244_2_hub_20261112_180106`
   → upload para `/www/fleahub`
2. Restaurar `hub.html` a partir de:
   `tool/reports/mission-244/provas/hub.html.pre244_2.bak`
3. Remover `/www/stripe-success/` se necessário (não existia antes).
