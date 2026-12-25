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
| Contato | Procurado pelo telefone (E.164, com e sem o nono dígito). Se não existe, é criado como lead. Contato com `telefone_valido: false` fica de fora e é contado em `conversations_skipped_invalid_phone`. Com `INVALID_PHONE=import`, essas conversas entram (e também as de telefone que não vira E.164): o contato é criado sem telefone (nenhum número é inventado), com o identificador original em `additional_attributes.import.telefone_original`, entra na blacklist (nada é enviado a ele: resposta, automação, IA, CSAT ou ligação), com o motivo na própria blacklist. A conversa não ganha nota. Contados em `conversations_invalid_phone_imported` e `contacts_blacklisted`. |
| Conversa | Resolvida. Com `OPEN_AS=keep`, mantém a situação de origem (`aberta`, `pendente`, `adiada`). No primeiro uso real, fique no padrão: conversa aberta pode disparar fluxo de IA ou de seguimento. A data de criação é a da primeira mensagem, quando ela é anterior. |
| Bloquear IA | Por padrão (`AI_BLOCK=none`), o contato importado fica como qualquer outro: se o cliente escrever de novo, a IA pode responder. Com `AI_BLOCK=created`, os contatos criados pela importação ganham "Bloquear IA" (contado em `contacts_ai_blocked`). Contato que já existia nunca muda. Desfazer o lote tira o bloqueio junto com o contato. |
| Atendente | Procurado pelo e-mail e, se não houver, pelo nome (só quando há um único). Sem usuário correspondente: a conversa fica sem atendente e o nome vai em `additional_attributes.import.atendente_origem` (sem nota). Contado em `assignees_unmatched`. |
| Mensagem | Data e status de entrega da origem. `evento` vira mensagem de atividade. `nota` ou `privada` vira nota privada. `modelo` guarda nome, idioma e parâmetros em `template_params`. O tipo de origem fica em `import.kind`. |
| Anúncio | `referral` vai em `content_attributes.referral` da primeira mensagem do cliente, que é o formato que o cartão de anúncio já lê. No fim de cada importação, cada uma dessas mensagens vira clique na página Anúncios com a data original, ganha a cópia da imagem do anúncio (quando o link da Meta ainda abre; senão, a imagem já guardada do mesmo anúncio, se houver) e o contato ganha a marca de lead da regra "Anúncio do WhatsApp", também com a data original, sem cartão no funil (`InboxHistoryImport::AdClicks`). Para importações antigas: `rake inbox_history:ad_clicks` (conta) e `APLICAR=1` (grava). Publicação (`source_type` "post") não é anúncio: mantém o cartão na mensagem, mas não vira clique nem lead (só é contada em `ad_posts_left_out`). Sem `referral` na origem, a conversa fica sem anúncio: nada é deduzido, nem pela marca de anúncio do contato no sistema de origem. |
| Resposta | `responde_a` vira `in_reply_to` quando a mensagem citada está na conversa. |
| Anexo | Vai para o armazenamento de sempre (S3). O mesmo `arquivo_id` é baixado uma vez só. Arquivo indisponível na origem pode vir do Chatwoot antigo (seção abaixo). Se não vier, a mensagem guarda nome e motivo em `import.unavailable_attachments` e, sem texto, mostra um aviso. Cada anexo guarda a origem em `meta.import_origin`: `exportacao` ou `chatwoot_antigo`. |
| Etiqueta | Criada na conta se ainda não existe, em minúsculas. |
| Origem Chatwoot | `origem_chatwoot` fica em `import.origem_chatwoot`, para conferência. |

## Fontes

- **API só leitura** (padrão). Contrato: `GET /totais?numero=`, `GET /conversas?numero=&desde=&cursor=&limite=`, `GET /conversas/:id/mensagens?cursor=&limite=` e `GET /anexos/:id/link`. O link do anexo vale 15 minutos e é pedido de novo se expirar. O importador fica abaixo de 60 chamadas por minuto e 3.000 por hora por padrão (downloads incluídos) e espera o `Retry-After` de um 429, em segundos ou data, também no download. O ritmo é parâmetro: `RITMO_POR_MIN`, `RITMO_POR_HORA`, `RITMO_POR_DIA` e `RITMO_DOWNLOAD_POR_MIN` (download com verba própria) no ambiente, ou `rake inbox_history:pace` com `POR_MIN=`, `POR_HORA=`, `POR_DIA=` e `DOWNLOAD_POR_MIN=`, que muda o ritmo das importações em andamento sem reiniciar. O teto é de 240 por minuto, 12.000 por hora, 100.000 por dia e 120 downloads por minuto. O limite é por chave da API: os processos com a mesma `RITMO_CHAVE` (padrão `v3`) dividem a mesma verba (Redis). Um 5xx da API, ou 3 respostas seguidas acima de `RITMO_LENTO_SEGUNDOS` (padrão 30 s, fora o `/totais`), põe o ritmo em modo degradado: todos caem para 60 por minuto e o processo iniciado com `RITMO_PARAR_SE_DEGRADADO=1` para. Para sair: `rake inbox_history:pace LIMPAR_DEGRADADO=1`. `VOLTAR_AO_PADRAO=1` apaga o ritmo salvo. Os `X-RateLimit-*` mostram outro limite e não são usados para esperar. Roda no servidor do Chatwoot: os dados vão direto da API para o banco, sem arquivo intermediário.

  **User-Agent obrigatório:** toda chamada, inclusive o download do link assinado, vai com `User-Agent: ChatwootImportador/1.0` (fixo no código, coberto por teste). Com o padrão do curl ou de uma biblioteca HTTP, ou vazio, o firewall do site bloqueia o endereço do servidor por 30 minutos no site inteiro, e os outros serviços que saem por ele param junto, inclusive a telefonia da UUCAB. Teste manual com curl a partir do servidor: sempre com `-A 'ChatwootImportador/1.0'`.
- **Arquivo JSON** (`FILE=`). Só para testes com dados fictícios. O exemplo do contrato está em `spec/fixtures/files/inbox_history_import/api_example.json`.

## Arquivos do Chatwoot antigo

Quando a exportação não tem o arquivo, mas a mensagem traz `origem_chatwoot.mensagem`, o arquivo pode vir da instalação antiga do Chatwoot:

1. O banco antigo é lido só para consulta (sessão `READ ONLY`, no mesmo servidor Postgres). A consulta só aceita as caixas antigas de `LEGACY_CHATWOOT_INBOX_IDS`.
2. O arquivo é baixado do bucket antigo e conferido pelo checksum salvo lá.
3. Uma cópia é gravada no armazenamento atual (nosso S3). Nenhum anexo importado aponta para o bucket antigo.

Regras:
- Se a exportação tem o arquivo, vale o da exportação. O antigo só entra no lugar de um arquivo indisponível.
- O arquivo antigo é ligado ao da exportação pelo nome. Se não houver nome igual, vale a mesma posição, quando os dois têm o mesmo número de arquivos.
- O mesmo arquivo antigo é baixado uma vez só (`meta.import_file_id` = `chatwoot-blob:<id>`).
- Pode rodar depois de uma importação já feita: o arquivo recuperado entra na mensagem e o aviso sai dela.
- Arquivo que o bucket antigo não tem continua com o aviso e é contado em `legacy_attachments_unavailable`.

Variáveis (só no ambiente, nunca no log):
- `LEGACY_CHATWOOT_DATABASE`: nome do banco antigo.
- `LEGACY_CHATWOOT_INBOX_IDS`: caixas antigas permitidas, por exemplo `48`.
- `LEGACY_STORAGE_BUCKET`, `LEGACY_STORAGE_ENDPOINT` e `LEGACY_STORAGE_REGION`.
- `LEGACY_STORAGE_ACCESS_KEY_ID` e `LEGACY_STORAGE_SECRET_ACCESS_KEY`: basta uma chave só de leitura.

Contagens: `legacy_attachments_imported`, `_reused`, `_skipped`, `_unavailable`, `_failed` e `legacy_attachments_not_found` (sem arquivo correspondente no banco antigo). A saída traz `files_by_origin` com o total por origem.

## Comandos

Variáveis: `INBOX_HISTORY_API_URL` (base `https://…/api/v1/exportacao/inbox`) e `INBOX_HISTORY_API_TOKEN`. O número pedido à API é o da caixa, e a importação recusa uma exportação de outro número.

```bash
# 1. Só contar (não grava nada)
ACCOUNT_ID=2 INBOX_ID=10 BATCH=lote-a DRY_RUN=1 bundle exec rake inbox_history:import

# 2. Lote pequeno, para conferir na tela
ACCOUNT_ID=2 INBOX_ID=10 BATCH=lote-a LIMIT=20 bundle exec rake inbox_history:import

# 3. O resto (o que já entrou é pulado)
ACCOUNT_ID=2 INBOX_ID=10 BATCH=lote-a bundle exec rake inbox_history:import

# 3a. Só algumas conversas de novo, pelo id da origem (ex.: as que falharam). As outras são puladas sem leitura
#     das mensagens; a listagem da origem é lida inteira. Com CONVERSAS, origem_x_lido não fecha com os totais.
ACCOUNT_ID=2 INBOX_ID=10 BATCH=lote-a CONVERSAS=c7,c9 bundle exec rake inbox_history:import

# 4. Conferir os arquivos do lote no armazenamento atual
ACCOUNT_ID=2 BATCH=lote-a bundle exec rake inbox_history:files_check

# 5. Não lidas: comparar com a origem (só mostra) e depois corrigir
ACCOUNT_ID=2 INBOX_ID=10 bundle exec rake inbox_history:unread_sync
ACCOUNT_ID=2 INBOX_ID=10 APLICAR=1 bundle exec rake inbox_history:unread_sync
#    ou pela lista em arquivo da origem (uma linha JSON por número; fica só no servidor do Chatwoot)
ACCOUNT_ID=2 INBOX_ID=10 NAO_LIDAS_FILE=tmp/nao_lidas.jsonl bundle exec rake inbox_history:unread_sync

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
- Texto com o caractere NUL (`\u0000`) da origem: o importador tira esse caractere, que o PostgreSQL não aceita. Antes, a conversa inteira falhava com "string contains null byte".
- `check.origem_x_lido`: cada total da origem (`mensagens`, `notas`, `eventos`, `anexos`, `anexos_indisponiveis`) contra o que foi lido. Cada mensagem conta uma vez, mesmo que a conversa apareça de novo. `anexos` e `anexos_indisponiveis` contam mensagens, não arquivos: como cada arquivo é baixado uma vez só, `attachments_imported` + `attachments_reused` pode ser menor. Numa caixa em uso, a origem cresce durante a importação; com `LIMIT` ou `SINCE`, a diferença é esperada.
- `check.lido_x_tratado.confere` deve ser `true`. É a soma das mensagens gravadas, das que já estavam e das deixadas de fora (`messages_left_out`, de contato sem telefone válido). Uma conversa que falhou não entra nessa soma.
- `conversations_failed` e `attachments_failed` devem ser 0.

`files_check` pergunta ao armazenamento por cada arquivo do lote. Confira:
- `por_origem`: anexos por origem (`exportacao` e `chatwoot_antigo`);
- `no_armazenamento` deve ser igual a `anexos`;
- `sem_arquivo`, `outro_servico` e `objeto_ausente` devem vir vazios (são ids de anexo);
- `arquivos_distintos`: o mesmo arquivo em várias mensagens conta uma vez;
- `avisos_de_anexo_indisponivel`: os arquivos que ficaram sem cópia;
- `confere` deve ser `true`. Em produção, ele também exige que o armazenamento seja o S3, não o disco.

`unread_sync` (passo 5) lê `GET /nao_lidas` da origem: as conversas com mensagem do cliente não lida e quantas. A importação marca toda conversa como vista quando a copia, então sem este passo nada aparece como não lido. O Chatwoot conta como não lida cada mensagem recebida depois do "visto por último" do atendente. Este passo põe esse horário logo antes da primeira não lida: a que a origem indica pelo id, ou, sem id, a de número `nao_lidas` contando do fim. Conversa resolvida ou adiada volta a aberta, para aparecer na lista do atendente.

Sem `APLICAR=1`, só mostra. Ele muda só com `update_all`: sem notificação, automação, webhook ou mensagem ao cliente. Na primeira vez, guarda em `additional_attributes.import.nao_lidas.antes` o status e os horários anteriores; a cada vez, guarda em `posto` o status e o "visto por último" que deixou. Rodar de novo não muda o que já está certo e nunca desfaz o que um atendente fez aqui depois: se ele abriu, resolveu ou adiou a conversa, ela vai para `lidas_aqui` e fica como está.

Os números de não lidas do menu (caixa, etiqueta, equipe e filtros) vêm de um cache no Redis. Cada conversa alterada passa pelo mesmo caminho de uma alteração feita por um atendente (`Conversations::UnreadCounts::Notifier`), e os filtros são invalidados no fim. Assim o menu já mostra o número novo, sem esperar o cache vencer.

No arquivo (`NAO_LIDAS_FILE`), a linha do número tem de vir inteira: `proximo_cursor` vazio e `total_conversas` igual ao número de itens. Se não vier, o passo para antes de mudar qualquer coisa.

Confira:
- `v3_conversas` e `v3_mensagens`: o que a origem tem como não lido;
- `chatwoot_antes` e `chatwoot_depois`: conversas não lidas aqui;
- `ausentes`: não lidas na origem que não estão nesta caixa (ids da origem);
- `falta_copiar`: a primeira não lida ainda não está aqui (chegou depois da cópia). Importe de novo e rode outra vez;
- `respondidas_aqui`: um atendente já respondeu aqui depois da primeira não lida. A origem não sabe disso, então a conversa fica como está;
- `lidas_aqui`: depois de um passo anterior, um atendente abriu, resolveu ou adiou a conversa aqui. Ela fica como está;
- `divergentes`: a contagem daqui não bate com a da origem. Por exemplo, a origem conta reação, clique em botão e ligação como não lidas;
- `so_no_chatwoot`: não lidas só aqui, por exemplo com mensagem nova depois da troca de número. Ficam como estão;
- `reabertas`: quantas voltaram a aberta, por status anterior;
- `nada_perdido` deve ser `true` depois do `APLICAR=1`. Ele só olha `ausentes`, `falta_copiar`, `divergentes` e o que falta corrigir. `respondidas_aqui` e `lidas_aqui` já foram tratadas por um atendente aqui.

A tela mostra no máximo 10 por conversa; o passo compara o número inteiro. Rode no fim de cada caixa e de novo na passada final.

A importação nunca cria nota própria na conversa (pedido do usuário, 25/12/2026). `notes_created` conta só as notas que vieram da origem. O que a equipe precisa saber fica em atributos do contato ou da conversa.

Anexo: só um 404 com `{"error":"anexo_indisponivel"}` vira aviso sem arquivo.

Recusa da origem: um 400, ou um 404 que não seja `anexo_indisponivel` (por exemplo `nao_encontrado`), em qualquer chamada ou download, para a importação inteira (`SourceRefused`). Nada é tentado de novo nem marcado como indisponível. É o que a origem responde quando o número sai da lista que ela exporta. A tarefa imprime `{"parado":true,"motivo":…,"stats":…}` e termina com erro. O que já foi gravado fica; avise a origem e, quando ela liberar o número, rode o mesmo lote de novo (ele pula o que já existe).

Espera: cada chamada à API espera até 90 s pela resposta, porque só a contagem de `/totais` pode passar de 12 s num número grande.

Download: um 401, 403 ou 410 no download pede um link novo uma vez. Um 502 (`arquivo_nao_entregue`) ou outro 5xx no download é tentado mais 2 vezes (espera de 2 e 4 s); se repetir, só esse anexo conta como falha (`attachments_failed`) e a importação segue. O arquivo pode ter sido apagado na origem; rodar o mesmo lote de novo tenta só os anexos que faltam.

## Limites conhecidos

- Desfazer mantém uma conversa criada pelo lote se ela recebeu mensagens ao vivo depois da importação. Só as mensagens importadas saem dela.
- Desfazer não tira:
  - as etiquetas postas numa conversa ao vivo que recebeu histórico;
  - o vínculo de um contato que já existia com a caixa;
  - as etiquetas novas criadas na conta.
- Mudança de status de entrega de uma mensagem já importada não é atualizada.
