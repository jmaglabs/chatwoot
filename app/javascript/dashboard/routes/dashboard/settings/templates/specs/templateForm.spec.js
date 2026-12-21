import {
  buildPayload,
  canAddButton,
  canAddCallPermission,
  emptyButton,
  emptyForm,
  fillVariables,
  formattedParts,
  formFromTemplate,
  headerMediaUrl,
  isSupportedTemplate,
  nextVariable,
  normalizeName,
  sampleCount,
  sampleFileError,
  validateForm,
} from '../templateForm';

const formWith = (changes = {}) => ({
  ...emptyForm(),
  name: 'atualizacao_pedido',
  body: { text: 'Pedido confirmado.', examples: [] },
  ...changes,
});
const errorKeys = (form, options = {}) =>
  Object.fromEntries(
    Object.entries(validateForm(form, { inboxId: '1', ...options })).map(
      ([field, { key }]) => [field, key]
    )
  );
const button = (type, changes) => ({ ...emptyButton(type), ...changes });

describe('templateForm', () => {
  it.each([
    ['Atualização do Pedido', 'atualizacao_do_pedido'],
    ['  PROMO -- Natal 2026! ', 'promo_natal_2026'],
    ['ja_esta_certo', 'ja_esta_certo'],
    ['!!!', ''],
  ])('adjusts the name %s to the Meta format', (name, expected) => {
    expect(normalizeName(name)).toBe(expected);
  });

  it('counts, adds and fills variables', () => {
    const text = 'Olá {{1}}, pedido {{2}}. Obrigado, {{1}}.';
    expect(sampleCount(text)).toBe(2);
    expect(nextVariable(text)).toBe('{{3}}');
    expect(fillVariables(text, ['Ana'])).toBe(
      'Olá Ana, pedido {{2}}. Obrigado, Ana.'
    );
  });

  it('accepts a complete form', () => {
    const form = formWith({
      header: { format: 'TEXT', text: 'Oi {{1}}', example: 'Ana' },
      body: { text: 'Pedido {{1}} saiu.', examples: ['123'] },
      footer: { text: 'Loja' },
      buttons: [
        button('QUICK_REPLY', { text: 'Ok' }),
        button('URL', {
          text: 'Ver',
          url: 'https://loja.com/{{1}}',
          example: '123',
        }),
        button('PHONE_NUMBER', { text: 'Ligar', phone_number: '+5511999999' }),
        button('COPY_CODE', { example: 'PROMO10' }),
      ],
    });
    expect(errorKeys(form)).toEqual({});
  });

  it.each([
    ['', 'REQUIRED'],
    ['a'.repeat(1025), 'TOO_LONG'],
    ['Olá {{nome}}!', 'VARIABLE_FORMAT'],
    ['Olá {{2}}!', 'VARIABLE_ORDER'],
    ['Olá {{1}} {{2}}!', 'ADJACENT_VARIABLES'],
    ['{{1}}, olá', 'EDGE_VARIABLES'],
    ['Olá {{1}}', 'EDGE_VARIABLES'],
  ])('refuses the message "%s"', (text, key) => {
    const form = formWith({ body: { text, examples: ['a', 'b'] } });
    expect(errorKeys(form)['body.text']).toBe(key);
  });

  it('asks for the inbox, the name, the samples and the header file', () => {
    const form = formWith({
      name: 'Com Espaço',
      header: { format: 'IMAGE', text: '', example: '' },
      body: { text: 'Olá {{1}} e {{2}}!', examples: ['Ana', ' '] },
      footer: { text: 'Oi {{1}}' },
    });
    expect(errorKeys(form, { inboxId: '' })).toEqual({
      inbox: 'INBOX_REQUIRED',
      name: 'NAME_FORMAT',
      'header.sample': 'SAMPLE_REQUIRED',
      'body.examples': 'SAMPLES_REQUIRED',
      'footer.text': 'FOOTER_VARIABLES',
    });
  });

  it('checks each button', () => {
    const form = formWith({
      buttons: [
        button('QUICK_REPLY'),
        button('URL', { text: 'Ver', url: 'loja.com' }),
        button('URL', { text: 'Ver', url: 'https://a.com/{{1}}/x' }),
        button('PHONE_NUMBER', { text: 'Ligar', phone_number: 'abc' }),
        button('COPY_CODE', { example: 'a'.repeat(21) }),
      ],
    });
    expect(errorKeys(form)).toEqual({
      'buttons.0.text': 'REQUIRED',
      'buttons.1.url': 'URL_FORMAT',
      'buttons.2.url': 'URL_VARIABLE',
      'buttons.2.example': 'SAMPLES_REQUIRED',
      'buttons.3.phone_number': 'PHONE_FORMAT',
      'buttons.4.example': 'TOO_LONG',
    });
  });

  it('limits the buttons and keeps the call permission alone', () => {
    const links = [button('URL'), button('URL')];
    expect(canAddButton(formWith(), 'URL')).toBe(true);
    expect(canAddButton(formWith({ buttons: links }), 'URL')).toBe(false);
    expect(canAddButton(formWith({ buttons: links }), 'QUICK_REPLY')).toBe(
      true
    );
    expect(canAddCallPermission(formWith({ buttons: links }))).toBe(false);
    expect(canAddCallPermission(formWith())).toBe(true);
    expect(
      canAddButton(formWith({ call_permission: true }), 'QUICK_REPLY')
    ).toBe(false);
  });

  it('refuses a media or variable header with the call permission', () => {
    const media = { format: 'IMAGE', text: '', example: '' };
    const variable = { format: 'TEXT', text: 'Oi {{1}}', example: 'Ana' };
    const plain = { format: 'TEXT', text: 'Oi', example: '' };
    const keys = header =>
      errorKeys(formWith({ call_permission: true, header }), { sample: {} });

    expect(keys(media)['header.format']).toBe('CALL_PERMISSION_HEADER');
    expect(keys(variable)['header.format']).toBe('CALL_PERMISSION_HEADER');
    expect(keys(plain)).toEqual({});
  });

  it('sends only the options of an authentication template', () => {
    const form = formWith({
      category: 'AUTHENTICATION',
      body: { text: '', examples: [], add_security_recommendation: true },
      footer: { text: 'x', code_expiration_minutes: '10' },
      buttons: [button('QUICK_REPLY')],
    });
    expect(errorKeys(form)).toEqual({});
    expect(buildPayload(form)).toEqual({
      name: 'atualizacao_pedido',
      language: 'pt_BR',
      category: 'AUTHENTICATION',
      body: { add_security_recommendation: true },
      footer: { code_expiration_minutes: '10' },
    });
    expect(
      errorKeys({ ...form, footer: { code_expiration_minutes: '91' } })
    ).toEqual({ 'footer.code_expiration_minutes': 'CODE_EXPIRATION' });
  });

  it('leaves out samples of variables that were removed', () => {
    const payload = buildPayload(
      formWith({ body: { text: 'Olá {{1}}!', examples: ['Ana', 'velho'] } })
    );
    expect(payload.body).toEqual({ text: 'Olá {{1}}!', examples: ['Ana'] });
  });

  it('checks the type and the size of the sample', () => {
    const file = (type, size) => ({ type, size });
    expect(sampleFileError(file('image/png', 10), 'IMAGE')).toBeNull();
    expect(sampleFileError(file('image/gif', 10), 'IMAGE').key).toBe(
      'SAMPLE_TYPE_IMAGE'
    );
    expect(
      sampleFileError(file('application/pdf', 17 * 1024 * 1024), 'DOCUMENT')
    ).toEqual({ key: 'SAMPLE_SIZE', params: { count: 16 } });
  });

  describe('templates saved at Meta', () => {
    const template = {
      id: '901',
      name: 'pedido',
      language: 'pt_BR',
      category: 'utility',
      components: [
        {
          type: 'HEADER',
          format: 'IMAGE',
          example: { header_handle: ['https://cdn.test/a.png'] },
        },
        {
          type: 'BODY',
          text: 'Olá {{1}}!',
          example: { body_text: [['Ana']] },
        },
        { type: 'FOOTER', text: 'Loja' },
        {
          type: 'BUTTONS',
          buttons: [
            { type: 'COPY_CODE', text: 'Copiar', example: ['PROMO'] },
            { type: 'QUICK_REPLY', text: 'Ok' },
            {
              type: 'URL',
              text: 'Ver',
              url: 'https://a.com/{{1}}',
              example: ['https://a.com/123'],
            },
          ],
        },
      ],
    };

    it('turns a template back into the form', () => {
      const form = formFromTemplate(template);
      expect(form).toMatchObject({
        name: 'pedido',
        category: 'UTILITY',
        header: { format: 'IMAGE' },
        body: { text: 'Olá {{1}}!', examples: ['Ana'] },
        footer: { text: 'Loja' },
        call_permission: false,
      });
      expect(form.buttons.map(({ type, example }) => [type, example])).toEqual([
        ['COPY_CODE', 'PROMO'],
        ['QUICK_REPLY', ''],
        ['URL', '123'],
      ]);
      expect(headerMediaUrl(template)).toBe('https://cdn.test/a.png');
      expect(formFromTemplate(template, { copy: true }).name).toBe(
        'pedido_copia'
      );
    });

    it('reads the call permission and the authentication options', () => {
      expect(
        formFromTemplate({
          ...template,
          components: [
            { type: 'BODY', text: 'Oi' },
            { type: 'call_permission_request' },
          ],
        }).call_permission
      ).toBe(true);

      const authentication = {
        ...template,
        category: 'AUTHENTICATION',
        components: [
          {
            type: 'BODY',
            text: 'Texto da Meta',
            add_security_recommendation: true,
          },
          { type: 'FOOTER', text: 'x', code_expiration_minutes: 5 },
          {
            type: 'BUTTONS',
            buttons: [
              {
                type: 'URL',
                url: 'https://www.whatsapp.com/otp/code/?otp_type=COPY_CODE',
              },
            ],
          },
        ],
      };
      expect(isSupportedTemplate(authentication)).toBe(true);
      expect(formFromTemplate(authentication)).toMatchObject({
        body: { text: '', add_security_recommendation: true },
        footer: { text: '', code_expiration_minutes: '5' },
        buttons: [],
      });
    });

    it.each([
      [
        'Flow button',
        { components: [{ type: 'BUTTONS', buttons: [{ type: 'FLOW' }] }] },
      ],
      ['carousel', { components: [{ type: 'BODY' }, { type: 'CAROUSEL' }] }],
      ['location', { components: [{ type: 'HEADER', format: 'LOCATION' }] }],
      ['named variables', { parameter_format: 'NAMED' }],
      ['no content', { components: [] }],
      [
        'one-tap code',
        {
          category: 'AUTHENTICATION',
          components: [
            {
              type: 'BUTTONS',
              buttons: [{ type: 'OTP', otp_type: 'ONE_TAP' }],
            },
          ],
        },
      ],
    ])('does not open here a template with %s', (_, changes) => {
      expect(isSupportedTemplate({ ...template, ...changes })).toBe(false);
      expect(isSupportedTemplate(template)).toBe(true);
    });
  });

  it('splits the text by the WhatsApp marks', () => {
    expect(formattedParts('Olá *Ana*, _hoje_ ~não~ ```x```')).toEqual([
      { text: 'Olá ', style: '' },
      { text: 'Ana', style: 'bold' },
      { text: ', ', style: '' },
      { text: 'hoje', style: 'italic' },
      { text: ' ', style: '' },
      { text: 'não', style: 'strike' },
      { text: ' ', style: '' },
      { text: 'x', style: 'mono' },
    ]);
    expect(formattedParts('nome_do_arquivo')).toEqual([
      { text: 'nome_do_arquivo', style: '' },
    ]);
  });
});
