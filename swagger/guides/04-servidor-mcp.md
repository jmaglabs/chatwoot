# Servidor MCP
MCP é um padrão para ligar uma IA, como Claude ou Codex, a outro sistema. Com ele, a IA usa este sistema por ferramentas prontas, sem você programar nada.

```
{{base_url}}/mcp
```

Há dois tipos de acesso. A chave decide o que a IA pode fazer, e uma chave nunca abre os dois.

## Acesso para atender conversas

A IA age como um robô da conta. Ela vê só as caixas em que o robô está ligado.

1. Abra **Configurações, Robôs** e crie um robô. A URL do webhook pode ficar em branco.
2. Clique em **Editar** no robô e copie o token de acesso.
3. Em **Caixas de entrada**, abra a caixa e escolha o robô. Cada caixa usa um robô externo ou os agentes de IA internos, nunca os dois.
4. Ligue a sua IA com o token, como nos exemplos abaixo.

| Ferramenta | O que faz |
| --- | --- |
| `list_inboxes` | Lista as caixas do robô |
| `list_conversations` | Lista as conversas, 25 por página |
| `get_conversation` | Lê uma conversa e as mensagens |
| `send_message` | Responde ao cliente. Só com a conversa pendente |
| `add_private_note` | Escreve uma nota que só a equipe vê |
| `update_labels` | Põe ou tira etiquetas |
| `list_handoff_targets` | Lista times e pessoas que podem receber a conversa |
| `handoff_to_human` | Passa a conversa para uma pessoa |
| `get_contact` | Lê um contato |
| `update_contact` | Altera um contato |

## Acesso para configurar os agentes de IA

A IA lê e melhora os agentes de IA da conta. Ela não vê conversas nem contatos, não liga nem desliga agentes e não exclui nada.

1. Com uma pessoa administradora, abra **Agentes de IA** e depois **Configurar com uma IA externa**.
2. Clique em **Criar acesso**, dê um nome e marque o que ela pode fazer.
3. Copie a chave. Ela aparece uma vez só.

| Permissão | Ferramentas |
| --- | --- |
| Sempre | `get_writing_guide`, `list_options`, `list_ai_agents`, `get_ai_agent`, `list_ai_agent_versions`, `get_ai_agent_version`, `list_ai_runs`, `get_ai_run`, `list_knowledge_articles`, `list_knowledge_files`, `get_knowledge_article` |
| Criar agentes e salvar rascunhos | `create_ai_agent`, `save_ai_agent_draft` |
| Escrever na Base de conhecimento | `create_knowledge_article`, `update_knowledge_article` |
| Testar agentes | `test_ai_agent_draft`. Cada teste gasta o limite de IA da conta |
| Publicar rascunhos | `publish_ai_agent_draft` |

## Ligar a sua IA

Claude Code, no terminal do seu computador:

```bash
claude mcp add --transport http atendimento {{base_url}}/mcp --header "Authorization: Bearer SUA_CHAVE"
```

Codex, no arquivo `~/.codex/config.toml`, com a chave na variável `ATENDIMENTO_MCP_KEY`:

```toml
[mcp_servers.atendimento]
url = "{{base_url}}/mcp"
bearer_token_env_var = "ATENDIMENTO_MCP_KEY"
```

Serve também qualquer cliente que aceite um servidor MCP por HTTP com a chave no cabeçalho `Authorization`.

## Chamar direto

O servidor recebe JSON-RPC 2.0 por `POST`, sem sessão. Esta chamada lista as ferramentas da sua chave:

```bash
curl '{{base_url}}/mcp' \
  -X POST \
  -H 'Authorization: Bearer SUA_CHAVE' \
  -H 'Content-Type: application/json' \
  -H 'Accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

Cada chamada pode ter até 256 KB. `GET` e `DELETE` respondem `405`, porque não há sessão aberta.

## Segurança

- Trate a chave como uma senha. Para parar um acesso, gere outro token no robô ou clique em **Revogar** em Agentes de IA.
- O acesso de configuração também para quando quem o criou deixa de ser administrador.
- Cada ferramenta usada fica em **Configurações, Auditoria**.
