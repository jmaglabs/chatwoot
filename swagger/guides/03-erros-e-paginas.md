# Erros, páginas e limites
## Códigos de resposta

| Código | O que quer dizer |
| --- | --- |
| 200, 201, 204 | Deu certo. Em 204 não há corpo |
| 400 | Falta um campo obrigatório |
| 401 | Token ausente ou inválido, ou a pessoa não tem permissão |
| 403 | A API ou o módulo está desligado na conta |
| 404 | Não existe nesta conta, ou a pessoa não pode ver |
| 409 | Outra pessoa alterou antes. Leia de novo e repita |
| 422 | Dados inválidos. A mensagem explica o que corrigir |
| 429 | Chamadas demais em pouco tempo. Espere e repita |
| 500 | Erro no sistema. Repita mais tarde |

O corpo do erro traz `message` ou `error`, com o texto. Algumas rotas mandam também `code`, um código fixo que o seu sistema pode comparar, e `attributes`, com os campos errados.

```json
{
  "message": "Dê um nome ao funil.",
  "attributes": ["name"]
}
```

Quando o módulo está desligado, a resposta é `403` com `"code": "module_disabled"`.

Cada pessoa abre só os sistemas que um administrador liberou para ela (Chat, Redes sociais, Links curtos). A rota de um sistema que a pessoa não tem responde `403` com `"code": "system_not_allowed"`. Se a instalação não tem aquele sistema, a resposta é `404` com `"code": "system_unavailable"`.

## Páginas

As listas longas vêm em páginas. Mande `page=2`, `page=3` e assim por diante, até a lista voltar vazia ou a resposta dizer que acabou. A quantidade por página está em cada rota.

## Limites

Há um limite de chamadas por minuto para cada endereço IP, e limites menores em buscas e relatórios. Ao receber `429`, espere alguns segundos antes de repetir.

## Datas e valores

- Datas com hora vão no formato ISO 8601, como `2026-01-15T18:00:00Z`. Algumas rotas originais usam segundos desde 1970.
- Valores em dinheiro vão em centavos: R$ 150,00 é `15000`.

## Receber avisos

Para saber de algo na hora, sem ficar perguntando à API, use [Webhooks](#/assunto/webhooks): o sistema chama um endereço seu quando chega uma mensagem, quando uma conversa muda e em outros eventos.
