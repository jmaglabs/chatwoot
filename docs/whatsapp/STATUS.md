# Status

Atualizado em 17/12/2026.

| Fase | Status | Evidência |
|---|---|---|
| 1. Diagnóstico | ✅ Concluída | AUDIT.md |
| 2. Pesquisa | ✅ Concluída | RESEARCH.md, LICENSING.md |
| 3. Prova de conceito | ⏸️ Aguardando o usuário | Plano em TESTING.md §1 |
| 4. Arquitetura | 📝 Proposta escrita | ARCHITECTURE.md, DECISIONS.md (a revisar com os números da PoC) |
| 5. Mensageria | ⏳ Não iniciada | — |
| 6. Telefonia | ⏳ Não iniciada | — |
| 7. Interface | ⏳ Não iniciada | — |
| 8. Administração | ⏳ Não iniciada | — |
| 9. Homologação | ⏳ Não iniciada | — |
| 10. Migração | ⏳ Não iniciada | — |

## Para começar a fase 3, o usuário precisa

1. Aprovar a recomendação (motor próprio em Go: whatsmeow + módulo de ligações derivado do meowcaller).
2. Fornecer **número A** (chip dedicado de teste, com WhatsApp no celular) e **número B** (outro celular autorizado).
3. Autorizar 2 a 3 dias de teste com esses números.
4. Aceitar o risco de termos de uso do WhatsApp (pode banir o número de teste).
5. Decidir se pede revisão jurídica do codec MLow agora ou antes de ligações em produção.

## Pendências e limitações conhecidas

- Nenhuma ligação ou mensagem foi testada de verdade: tudo está provado só por leitura de código.
- Estrelas e issues dos repositórios são aproximados (limite da API do GitHub na coleta).

## Histórico

- 16–17/12/2026: fases 1 e 2 e plano da fase 3 (branch `docs/whatsapp-nativo-diagnostico`).
