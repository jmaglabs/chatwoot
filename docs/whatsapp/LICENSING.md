# Licenças

Análise técnica, **não é parecer jurídico**. Nenhum código de terceiros foi incorporado nesta etapa.

## 1. Licenças envolvidas

| Componente | Licença | Tipo | O que obriga | Compatível com o fork (MIT, uso como serviço) |
|---|---|---|---|---|
| Fork jmaglabs/chatwoot | MIT (sem `enterprise/`) | Permissiva | Manter o aviso de copyright | — |
| chatwoot `enterprise/` | Licença Enterprise (paga) | Proprietária | Uso em produção só com assinatura | **Não copiar** |
| tulir/whatsmeow | MPL-2.0 | Copyleft por arquivo | Se **distribuir** binário, publicar o código dos arquivos MPL alterados. Arquivos novos podem ter outra licença. | Sim. Uso interno (SaaS) não é distribuição. |
| purpshell/meowcaller | MIT | Permissiva | Manter aviso e licença | Sim |
| polymorfa/hypermeow | MPL-2.0 | Copyleft por arquivo | Igual ao whatsmeow | Sim, mas evitar (fork de empresa) |
| pion/webrtc, pion/opus, pion/turn, pion/dtls, pion/sctp | MIT | Permissiva | Manter aviso | Sim |
| hraban/opus + libopus | MIT + BSD-3 | Permissiva | Manter avisos | Sim (se usado) |
| coturn | BSD-3-Clause | Permissiva | Manter aviso | Sim (imagem separada) |
| devlikeapro/waha, gows-plus | Apache-2.0 | Permissiva com patente | Aviso, NOTICE, marcar arquivos alterados | Sim (já em uso como serviço externo) |
| oxidezap/whatsapp-rust | MIT | Permissiva | Manter aviso | Sim (plano B) |
| AstraOnlineWeb/AstraCalls | **AGPL-3.0** | Copyleft de rede | Quem usa ou altera e oferece pela rede tem de publicar **todo** o código do serviço | **Não incorporar.** Só estudar. |
| JotaDev66/WaCalls | MIT | Permissiva | Manter aviso | Sim, mas é demonstração |
| Evolution API / evolution-go | Apache-2.0 + condições extras | Não OSI | Aviso visível de uso, logo | Evitar |
| `edgardmessias/opus_mlow` | BSD (libopus) declarado; código MLow de origem incerta | Incerta | — | Evitar |
| Codec MLow (Meta) | Proprietário da Meta | — | Todas as versões abertas vêm de engenharia reversa | **Revisão jurídica** |

## 2. Regras práticas

1. **MIT, BSD, Apache**: pode usar e alterar. Manter os avisos num arquivo `THIRD_PARTY_NOTICES.md`
   do motor e, no Apache, o `NOTICE`.
2. **MPL-2.0 (whatsmeow)**: usar como dependência sem alterar os arquivos dele. Se for preciso
   alterar um arquivo do whatsmeow, manter a alteração num fork público com a mesma licença.
   Código nosso em arquivos próprios fica com a nossa licença.
3. **AGPL-3.0 (AstraCalls)**: não copiar, não traduzir trechos, não "se inspirar linha a linha".
   Ler para entender o protocolo é permitido; o código do motor deve vir do whatsmeow, do
   meowcaller (MIT) e de escrita própria. Registrar a origem de cada módulo do motor.
4. **`enterprise/` do Chatwoot**: não copiar. O fork já tem backend próprio de ligações.
5. **Binários prontos** (`.so`, `.dll`, `.wasm` de terceiros): proibidos no repositório e na imagem.
   Tudo compilado a partir do código-fonte no CI.
6. **Licença do motor**: sugestão MIT, igual ao fork, com o aviso MPL das dependências.

## 3. Pontos que pedem revisão jurídica

| Ponto | Por quê | Sugestão |
|---|---|---|
| Codec MLow | Codec proprietário da Meta reimplementado por engenharia reversa; o meowcaller inclui tabelas (`mlow/*.bin`) derivadas. Direito autoral e patente desconhecidos. | Consultar advogado antes de colocar ligações em produção. A PoC pode seguir (uso interno, sem distribuição). |
| Termos de uso do WhatsApp | Qualquer cliente não oficial viola os Termos de Serviço; risco de banimento do número e de ação da Meta. | Aceite expresso do usuário; usar só em números que a empresa aceita perder. |
| Gravação de ligação (LGPD) | Dado pessoal sensível ao contexto; exige base legal e aviso. | Gravação desligada por padrão; política de retenção (ver SECURITY.md). |
| Uso do AstraCalls como serviço separado | Mesmo sem copiar código, rodar versão alterada pela rede obriga a publicar o código dele. | Não adotar sem parecer. |

## 4. Conclusão

A combinação recomendada (whatsmeow MPL + meowcaller MIT + pion MIT + código próprio MIT) é
compatível com o fork sem obrigação de abrir o código do Chatwoot. O único ponto que **precisa** de
advogado antes da produção é o codec MLow (e o risco de termos de uso, que é comercial, não de licença).
