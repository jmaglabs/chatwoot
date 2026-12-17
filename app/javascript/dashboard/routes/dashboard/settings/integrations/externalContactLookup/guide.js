// Code samples and the "Copy instructions for AI" text of the external contact lookup
// guide. Kept out of the i18n files because code uses braces, which vue-i18n reads as
// placeholders. Every sample uses a placeholder token, never the real one.

export const TOKEN_PLACEHOLDER = 'SEU_TOKEN_AQUI';

export const RESPONSE_FOUND_SAMPLE = `{
  "found": true,
  "name": "Maria Exemplo",
  "external_id": "CLI-0001",
  "profile_url": "https://seusistema.com.br/clientes/CLI-0001",
  "fields": [
    { "label": "Plano", "value": "Ouro", "type": "badge", "color": "green" },
    { "label": "Cliente desde", "value": "2021-03-04", "type": "date" },
    { "label": "Pedidos", "value": 12, "type": "number" }
  ]
}`;

export const RESPONSE_NOT_FOUND_SAMPLE = `{ "found": false }`;

export const NODE_SAMPLE = `// Node.js + Express
const express = require('express');
const crypto = require('crypto');
const app = express();

const TOKEN = process.env.CHATWOOT_LOOKUP_TOKEN; // nunca no código

function tokenOk(header = '') {
  const sent = Buffer.from(header.replace(/^Bearer /, ''));
  const expected = Buffer.from(TOKEN || '');
  return sent.length === expected.length && crypto.timingSafeEqual(sent, expected);
}

// Celular do Brasil: procura com e sem o 9 depois do DDD.
function phoneVariants(phone = '') {
  const list = [phone];
  const m = phone.match(/^\\+55(\\d{2})(9?)(\\d{8})$/);
  if (m) list.push(\`+55\${m[1]}\${m[2] ? '' : '9'}\${m[3]}\`);
  return list;
}

app.get('/api/chatwoot/contato', async (req, res) => {
  if (!tokenOk(req.get('Authorization'))) return res.status(401).json({ error: 'unauthorized' });

  const { phone, email, identifier } = req.query;
  const client = await findClient({ phones: phone ? phoneVariants(phone) : [], email, identifier });
  if (!client) return res.json({ found: false });

  res.json({
    found: true,
    name: client.name,
    external_id: String(client.id),
    profile_url: \`https://seusistema.com.br/clientes/\${client.id}\`,
    fields: [{ label: 'Plano', value: client.plan, type: 'badge', color: 'green' }],
  });
});`;

export const PHP_SAMPLE = `<?php
// Laravel: routes/api.php
use Illuminate\\Http\\Request;
use Illuminate\\Support\\Facades\\Route;

Route::get('/chatwoot/contato', function (Request $request) {
    $expected = (string) config('services.chatwoot_lookup.token'); // .env, nunca no código
    if (! hash_equals($expected, (string) $request->bearerToken())) {
        return response()->json(['error' => 'unauthorized'], 401);
    }

    $phones = [];
    if ($phone = $request->query('phone')) {
        $phones[] = $phone;
        // Celular do Brasil: procura com e sem o 9 depois do DDD.
        if (preg_match('/^\\+55(\\d{2})(9?)(\\d{8})$/', $phone, $m)) {
            $phones[] = '+55'.$m[1].($m[2] ? '' : '9').$m[3];
        }
    }

    $client = \\App\\Models\\Client::query()
        ->when($phones, fn ($q) => $q->orWhereIn('phone', $phones))
        ->when($request->query('email'), fn ($q, $email) => $q->orWhere('email', $email))
        ->when($request->query('identifier'), fn ($q, $id) => $q->orWhere('code', $id))
        ->first();

    if (! $client) {
        return response()->json(['found' => false]);
    }

    return response()->json([
        'found' => true,
        'name' => $client->name,
        'external_id' => (string) $client->code,
        'profile_url' => 'https://seusistema.com.br/clientes/'.$client->code,
        'fields' => [
            ['label' => 'Plano', 'value' => $client->plan, 'type' => 'badge', 'color' => 'green'],
        ],
    ]);
});`;

export const curlSample = endpointUrl => {
  const url = endpointUrl || 'https://seusistema.com.br/api/chatwoot/contato';
  const separator = url.includes('?') ? '&' : '?';
  return `curl -i "${url}${separator}phone=%2B5541999990000" \\
  -H "Authorization: Bearer ${TOKEN_PLACEHOLDER}" \\
  -H "Accept: application/json"`;
};

const AI_PROMPT_PT =
  endpointUrl => `Preciso criar no meu sistema um endereço de API para o Chatwoot consultar se um contato tem cadastro. Crie o código seguindo exatamente este contrato.

Requisição que o Chatwoot faz:
- Método GET no endereço ${endpointUrl || '(o endereço que eu vou configurar, com https)'}.
- Cabeçalho Authorization: Bearer <token>. Compare com o token guardado numa variável de ambiente (nunca no código), com comparação de tempo constante. Se não bater, responda 401.
- Parâmetros na URL (um ou mais): phone (formato internacional E.164, ex.: +5541999990000), email e identifier.

Resposta:
- Status 200 e Content-Type: application/json, em menos de 5 segundos e com menos de 100 KB.
- Se não achar o cadastro: {"found": false}
- Se achar: {"found": true, "name": "...", "external_id": "...", "profile_url": "https://...", "fields": [{"label": "...", "value": "...", "type": "text"}]}
- found é booleano (true/false, sem aspas). name é obrigatório quando found é true.
- fields: no máximo 20 itens; type pode ser text, number, date, link (só https) ou badge; color do badge pode ser green, yellow, red ou gray.

Regras:
- Celular do Brasil: procure o telefone com e sem o 9 depois do DDD (ex.: +5541999990000 e +554199990000).
- Devolva só o mínimo para o atendimento. Nunca devolva CPF completo, senhas, dados de cartão ou dados de saúde.
- Não grave log com telefone, e-mail ou token.
- Crie índice no banco para telefone, e-mail e identificador.
- Inclua um teste automatizado e um exemplo de chamada com curl.`;

const AI_PROMPT_EN =
  endpointUrl => `I need to add an API endpoint to my system so Chatwoot can check whether a contact is registered. Write the code following this contract exactly.

Request made by Chatwoot:
- GET to ${endpointUrl || '(the https address I will configure)'}.
- Header Authorization: Bearer <token>. Compare it with the token stored in an environment variable (never in the code), using a constant-time comparison. If it does not match, return 401.
- Query parameters (one or more): phone (international E.164 format, e.g. +5541999990000), email and identifier.

Response:
- Status 200 and Content-Type: application/json, in under 5 seconds and under 100 KB.
- When the contact is not found: {"found": false}
- When found: {"found": true, "name": "...", "external_id": "...", "profile_url": "https://...", "fields": [{"label": "...", "value": "...", "type": "text"}]}
- found is a boolean (true/false, no quotes). name is required when found is true.
- fields: at most 20 items; type can be text, number, date, link (https only) or badge; badge color can be green, yellow, red or gray.

Rules:
- Brazilian mobile numbers: search the phone with and without the 9 after the area code (e.g. +5541999990000 and +554199990000).
- Return only what support agents need. Never return full tax IDs, passwords, card data or health data.
- Do not log phone numbers, e-mails or the token.
- Add database indexes for phone, e-mail and identifier.
- Include an automated test and a curl example.`;

export const buildAiPrompt = ({ locale, endpointUrl }) =>
  String(locale || '').startsWith('pt')
    ? AI_PROMPT_PT(endpointUrl)
    : AI_PROMPT_EN(endpointUrl);
