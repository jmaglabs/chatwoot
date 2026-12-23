# Importar histórico de uma caixa externa

Traz para uma caixa do WhatsApp no Chatwoot as conversas antigas de outro sistema de atendimento. O primeiro uso é o inbox antigo da UUCAB. Código em `app/services/inbox_history_import/`, comandos em `lib/tasks/inbox_history_import.rake`.

## Regras de segurança

- **Nada sai para o cliente.** Conversas, mensagens, contatos e etiquetas são gravados com `insert_all`, sem os callbacks dos modelos. Por isso não há envio no WhatsApp, webhook, automação, agente de IA, pesquisa de satisfação nem notificação a atendentes. O único evento emitido é o aviso para a tela dos atendentes recarregar a lista de etiquetas, quando uma etiqueta nova é criada.
- **Pode rodar de novo.** A conversa guarda o id de origem em `identifier` (`inbox_history_import:<id>`). Cada mensagem guarda o seu em `additional_attributes.import.external_id`, e cada anexo em `meta.import_external_id`. Uma mensagem cujo id do WhatsApp (wamid) já está na caixa não é gravada de novo. Se o cliente já tem uma conversa ao vivo com uma dessas mensagens, o histórico entra nela.
- **Pode ser desfeito.** Todo registro criado leva `additional_attributes.import.batch`. Desfazer um lote apaga só o que ele criou.
- **O log não tem dado de cliente.** Só ids e contagens. O token da API vem do ambiente e não aparece no log.

## Como cada dado entra

| Origem | No Chatwoot |
|---|---|
| Contato | Procurado pelo telefone (E.164, com e sem o nono dígito). Se não existe, é criado como lead. Contato com `telefone_valido: false` fica de fora e é contado em `conversations_skipped_invalid_phone`. |
| Conversa | Resolvida. Com `OPEN_AS=keep`, mantém a situação de origem (`aberta`, `pendente`, `adiada`). No primeiro uso real, fique no padrão: conversa aberta pode disparar fluxo de IA ou de seguimento. A data de criação é a da primeira mensagem, quando ela é anterior. |
| Atendente | Procurado pelo e-mail e, se não houver, pelo nome (só quando há um único). Sem usuário correspondente: a conversa fica sem atendente e ganha uma nota privada com o nome. |
| Mensagem | Data e status de entrega da origem. `evento` vira mensagem de atividade. `nota` ou `privada` vira nota privada. `modelo` guarda nome, idioma e parâmetros em `template_params`. O tipo de origem fica em `import.kind`. |
| Anúncio | `referral` vai em `content_attributes.referral` da primeira mensagem do cliente, que é o formato que o cartão de anúncio já lê. |
| Resposta | `responde_a` vira `in_reply_to` quando a mensagem citada está na conversa. |
| Anexo | Vai para o armazenamento de sempre (S3). O mesmo `arquivo_id` é baixado uma vez só. Arquivo indisponível na origem não é baixado: a mensagem guarda nome e motivo em `import.unavailable_attachments` e, sem texto, mostra um aviso. |
| Etiqueta | Criada na conta se ainda não existe, em minúsculas. |
| Origem Chatwoot | `origem_chatwoot` fica em `import.origem_chatwoot`, para conferência. |

## Fontes

- **API só leitura** (padrão). Contrato: `GET /totais?numero=`, `GET /conversas?numero=&desde=&cursor=&limite=`, `GET /conversas/:id/mensagens?cursor=&limite=` e `GET /anexos/:id/link`. O link do anexo vale 15 minutos e é pedido de novo se expirar. O importador fica abaixo de 60 chamadas por minuto e 3.000 por hora, e espera o `Retry-After` de um 429. Roda no servidor do Chatwoot: os dados vão direto da API para o banco, sem arquivo intermediário.
- **Arquivo JSON** (`FILE=`). Só para testes com dados fictícios. O exemplo do contrato está em `spec/fixtures/files/inbox_history_import/api_example.json`.

## Comandos

Variáveis: `INBOX_HISTORY_API_URL` (base `https://…/api/v1/exportacao/inbox`) e `INBOX_HISTORY_API_TOKEN`. O número pedido à API é o da caixa, e a importação recusa uma exportação de outro número.

```bash
# 1. Só contar (não grava nada)
ACCOUNT_ID=2 INBOX_ID=10 BATCH=lote-a DRY_RUN=1 bundle exec rake inbox_history:import

# 2. Lote pequeno, para conferir na tela
ACCOUNT_ID=2 INBOX_ID=10 BATCH=lote-a LIMIT=20 bundle exec rake inbox_history:import

# 3. O resto (o que já entrou é pulado)
ACCOUNT_ID=2 INBOX_ID=10 BATCH=lote-a bundle exec rake inbox_history:import

# Desfazer um lote
ACCOUNT_ID=2 BATCH=lote-a bundle exec rake inbox_history:rollback_plan
ACCOUNT_ID=2 BATCH=lote-a CONFIRM=desfazer bundle exec rake inbox_history:rollback
```

A saída é um JSON com:
- `source_totals`: os totais da origem, lidos antes de começar;
- `stats`: as contagens;
- `check`: a conferência;
- `unmatched_agents`: os atendentes sem usuário na conta.

Confira:
- `check.origem_x_lido`: cada total da origem (`mensagens`, `notas`, `eventos`, `anexos`, `anexos_indisponiveis`) contra o que foi lido. Cada mensagem conta uma vez, mesmo que a conversa apareça de novo. `anexos` e `anexos_indisponiveis` contam mensagens, não arquivos: como cada arquivo é baixado uma vez só, `attachments_imported` + `attachments_reused` pode ser menor. Numa caixa em uso, a origem cresce durante a importação; com `LIMIT` ou `SINCE`, a diferença é esperada.
- `check.lido_x_tratado.confere` deve ser `true`. É a soma das mensagens gravadas, das que já estavam e das deixadas de fora (`messages_left_out`, de contato sem telefone válido). Uma conversa que falhou não entra nessa soma.
- `conversations_failed` e `attachments_failed` devem ser 0.

A nota "Atendente no sistema de origem" é contada em `assignee_notes_created`, fora de `notes_created`, porque não existe na origem.

Anexo: só um 404 com `{"error":"anexo_indisponivel"}` vira aviso sem arquivo. Outro 404, como `nao_encontrado`, conta como falha. Um 401, 403 ou 410 no download pede um link novo uma vez.

## Limites conhecidos

- Desfazer mantém uma conversa criada pelo lote se ela recebeu mensagens ao vivo depois da importação. Só as mensagens importadas saem dela.
- Desfazer não tira:
  - as etiquetas postas numa conversa ao vivo que recebeu histórico;
  - o vínculo de um contato que já existia com a caixa;
  - as etiquetas novas criadas na conta.
- Mudança de status de entrega de uma mensagem já importada não é atualizada.
