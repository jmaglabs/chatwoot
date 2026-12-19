# Autenticação
Mande o token em todas as chamadas, no cabeçalho `Authorization`:

```
Authorization: Bearer SEU_TOKEN
```

O cabeçalho antigo `api_access_token: SEU_TOKEN` também funciona. Use um ou outro.

## Qual token usar

| Token | Onde pegar | O que ele abre |
| --- | --- | --- |
| Pessoa | **Configurações do perfil**, em Token de acesso | Tudo o que a pessoa pode fazer no sistema |
| Robô | **Configurações, Robôs**, em Editar | Só conversas: criar, ler, mudar situação, prioridade, responsável e etiquetas, e enviar mensagens |
| Instalação | Painel de administração da instalação | Contas, pessoas e robôs da instalação inteira |

A maioria das rotas usa o token de uma pessoa. O token do robô só vale nas rotas que mostram **Robô** em Quem pode usar.

## Permissão

O token age como a pessoa dona dele. Um agente vê só as caixas, os funis e as conversas que já vê no sistema. Rotas marcadas com **Só administrador** recusam o token de um agente.

Para uma integração, crie uma pessoa só para ela, com a menor permissão que resolve. Assim você troca o token sem afetar ninguém da equipe.

## Cuide do token

- Trate o token como uma senha. Não coloque em site, aplicativo do cliente nem repositório de código.
- Chame a API pelo seu servidor, não pelo navegador de quem visita o seu site.
- Se o token vazar, gere outro em **Configurações do perfil**. O antigo para na hora.

## API desligada

Cada conta pode desligar o acesso por API. Nesse caso, a resposta é `403`.
