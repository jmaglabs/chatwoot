# Introdução
Com a API, o seu sistema lê e altera os dados da sua conta: contatos, conversas, mensagens, funis, casos, follow-ups e muito mais. Cada página desta referência mostra o endereço, os campos, um exemplo de chamada e um exemplo de resposta.

## Endereço

Todas as chamadas vão para este endereço, sempre com HTTPS:

```
{{base_url}}
```

Quase todas as rotas levam o número da conta, em `account_id`. Ele aparece no endereço do sistema quando você está dentro da conta: em `/app/accounts/1/dashboard`, o número é `1`.

## Primeira chamada

1. Abra **Configurações do perfil** no sistema e copie o **Token de acesso**.
2. Troque `SEU_TOKEN` e rode o exemplo. Ele mostra os dados da pessoa dona do token e as contas dela.

```bash
curl '{{base_url}}/api/v1/profile' \
  -H 'Authorization: Bearer SEU_TOKEN'
```

```javascript
const resposta = await fetch('{{base_url}}/api/v1/profile', {
  headers: { Authorization: 'Bearer SEU_TOKEN' },
});
console.log(await resposta.json());
```

## Como ler esta referência

- **Novo** marca as rotas que só este sistema tem. As outras seguem a API original e funcionam com integrações já prontas.
- **Só administrador** quer dizer que o token precisa ser de uma pessoa administradora da conta.
- **Módulo** quer dizer que a rota depende de uma função que a conta pode ligar ou desligar.
- **Testar** faz a chamada de verdade, na sua conta, com o token que você digitar. O token fica só na página aberta e some quando você fecha ou recarrega. Ações que criam, mudam ou apagam pedem confirmação antes.

## Arquivo OpenAPI

A referência inteira também existe em um arquivo no formato OpenAPI 3.1, que ferramentas como Postman e Insomnia importam: [baixar o arquivo](/api-reference/openapi.json?download=1).
