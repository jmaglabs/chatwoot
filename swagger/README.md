# Referência da API

A página pública `/api-reference` mostra o arquivo OpenAPI desta pasta, em português e só com as rotas que esta instalação tem.

## Criei uma rota nova. E agora?

O teste `spec/swagger/routes_coverage_spec.rb` falha até a rota ter um destes destinos:

1. **Quem integra vai usar:** documente.
   - Escreva a rota em `paths/application/fork/<assunto>.yml` e aponte para ela em `paths/index.yml`, depois da marca `FORK`.
   - Objeto que se repete vai em `definitions/resource/fork/` e em `definitions/index.yml`.
   - Textos em português, com exemplos fictícios. Preencha `tags` (o assunto do menu), `operationId` (vira o endereço da rota na página), `x-new: true`, `x-permission` (`administrator` ou `agent`), `x-module` (quando depende de um módulo) e `security`.
   - Assunto novo entra em `tags` e em `x-menu`, no `index.yml`.
2. **Só a tela usa, ou ela recebe avisos de fora:** registre em `routes_registry.yml`, com o motivo.

Rotas do Super Admin, que devolvem segredo ou que recebem webhook nunca entram na referência.

Depois rode:

```sh
bundle exec rails swagger:build
bundle exec rspec spec/swagger
```

`access_spec.rb` chama cada rota documentada sem token e com token de administrador, de agente e de robô, e compara com o que a página diz. Rota com ID no endereço precisa de um registro em `records`, nesse arquivo.

## O que tem aqui

| Caminho | Para que serve |
| --- | --- |
| `index.yml`, `paths/`, `definitions/`, `parameters/` | A origem do arquivo OpenAPI |
| `swagger.json`, `tag_groups/` | Gerados pelo `swagger:build`. Não edite à mão |
| `translations/pt_BR.yml` | Tradução dos textos das rotas originais |
| `guides/` | Páginas de texto: introdução, autenticação, erros e MCP |
| `routes_registry.yml` | Rotas fora da referência, com o motivo. `pending` é o que falta documentar |

`ApiReference::Document` junta tudo, com o nome e o endereço da instalação. A página fica em `app/javascript/apiReference`.
