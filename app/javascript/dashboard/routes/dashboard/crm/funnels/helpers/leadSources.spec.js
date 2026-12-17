import {
  assignableAgents,
  curlExample,
  eventTone,
  customFieldError,
  fieldKeyFromLabel,
  formFieldsPayload,
  formNameErrors,
  htmlFormExample,
  leadSample,
  leadSourceInboxes,
  requiredFormNames,
  sourceFormFields,
} from './leadSources';

const CUSTOM = [
  {
    key: 'empresa',
    kind: 'custom',
    label: 'Empresa',
    type: 'text',
    enabled: true,
    required: true,
  },
  {
    key: 'plano',
    kind: 'custom',
    label: 'Plano',
    type: 'list',
    options: ['Básico', 'Completo'],
    enabled: true,
    required: false,
    form_key: 'plan',
  },
];

const FORM_TEXTS = {
  name: 'Nome',
  email: 'E-mail',
  phone: 'Telefone',
  title: 'Assunto',
  value: 'Valor',
  notes: 'Mensagem',
  submit: 'Enviar',
};

describe('lead source helpers', () => {
  it('colors deliveries: received green, test neutral, refused red', () => {
    expect(eventTone({ status: 'accepted', error_code: null })).toBe('success');
    expect(
      eventTone({ status: 'accepted', error_code: 'conversation_not_created' })
    ).toBe('neutral');
    expect(eventTone({ status: 'test' })).toBe('neutral');
    expect(eventTone({ status: 'rejected' })).toBe('failure');
  });

  it('offers admins and funnel members as the default person', () => {
    const agents = [
      { id: 1, role: 'administrator' },
      { id: 2, role: 'agent' },
      { id: 3, role: 'agent' },
    ];

    expect(
      assignableAgents(agents, { member_ids: [3] }).map(a => a.id)
    ).toEqual([1, 3]);
    expect(assignableAgents(agents, { member_ids: [] })).toHaveLength(3);
    expect(assignableAgents(agents, null)).toEqual([]);
  });

  it('only offers inboxes that can open a conversation', () => {
    const inboxes = [
      { id: 1, channel_type: 'Channel::Api' },
      { id: 2, channel_type: 'Channel::Telegram' },
      { id: 3, channel_type: 'Channel::Whatsapp' },
    ];

    expect(leadSourceInboxes(inboxes).map(inbox => inbox.id)).toEqual([1, 3]);
  });

  it('builds a curl command with the address', () => {
    const command = curlExample('https://app.example.com/crm/leads/abc', {
      nome: "Maria D'Ávila",
    });

    expect(command).toContain(
      "curl -X POST 'https://app.example.com/crm/leads/abc'"
    );
    expect(command).toContain(`-d '{"nome":"Maria D'\\''Ávila"}'`);
  });

  it('builds an HTML form with the fields turned on', () => {
    const fields = sourceFormFields({
      form_fields: [
        { key: 'notes', kind: 'standard', enabled: false },
        { key: 'phone', kind: 'standard', enabled: true, form_key: 'whatsapp' },
        ...CUSTOM,
      ],
    });
    const html = htmlFormExample(
      'https://app.example.com/crm/leads/abc',
      fields,
      FORM_TEXTS
    );

    expect(html).toContain(
      '<form action="https://app.example.com/crm/leads/abc" method="post">'
    );
    expect(html).toContain('<input name="nome" placeholder="Nome" required>');
    expect(html).toContain('name="whatsapp" type="tel"');
    expect(html).not.toContain('textarea');
    expect(html).toContain(
      '<input name="empresa" placeholder="Empresa" required>'
    );
    expect(html).toContain('<select name="plan">');
    expect(html).toContain('<option value="Básico">Básico</option>');
    expect(html).toContain('<button type="submit">Enviar</button>');
  });

  it('reads old sources from the field mapping', () => {
    const fields = sourceFormFields({
      field_mapping: { email: 'contato.email' },
    });

    expect(fields.map(field => field.key)).toEqual([
      'name',
      'email',
      'phone',
      'title',
      'value',
      'notes',
    ]);
    expect(fields[1].form_key).toBe('contato.email');
    expect(fields.every(field => field.enabled)).toBe(true);
  });

  it('builds a sample lead keyed by the form names', () => {
    const fields = sourceFormFields({ form_fields: CUSTOM });

    expect(
      leadSample(fields, { name: 'Maria', title: 'T', notes: 'Oi', text: 'X' })
    ).toEqual({
      nome: 'Maria',
      email: 'maria@example.com',
      telefone: '+55 11 90000-0000',
      titulo: 'T',
      valor: '1500',
      mensagem: 'Oi',
      empresa: 'X',
      plan: 'Básico',
    });
  });

  it('lists the required form names', () => {
    const fields = sourceFormFields({ form_fields: CUSTOM });

    expect(requiredFormNames(fields, true, 'ou')).toEqual([
      'nome',
      'email ou telefone',
      'empresa',
    ]);
    expect(requiredFormNames(fields, false, 'ou')).toEqual(['empresa']);
  });

  it('makes a key from a field name', () => {
    expect(fieldKeyFromLabel('Data do Evento')).toBe('data_do_evento');
    expect(fieldKeyFromLabel('Nº de funcionários')).toBe('n_de_funcionarios');
    expect(fieldKeyFromLabel('2º contato')).toBe('campo_2_contato');
    expect(fieldKeyFromLabel('   ')).toBe('');
  });

  it('finds form names with spaces or used twice', () => {
    const fields = sourceFormFields({
      form_fields: [
        {
          key: 'title',
          kind: 'standard',
          enabled: true,
          form_key: 'meu titulo',
        },
        { key: 'notes', kind: 'standard', enabled: true, form_key: 'EMAIL' },
        { key: 'value', kind: 'standard', enabled: false, form_key: 'nome' },
      ],
    });

    expect(formNameErrors(fields)).toEqual({
      title: 'INVALID',
      notes: 'TAKEN',
    });
  });

  it('checks a new custom field', () => {
    const fields = sourceFormFields({ form_fields: CUSTOM });
    const field = { label: 'Cidade', key: 'cidade', type: 'text', options: [] };

    expect(customFieldError(field, fields)).toBe('');
    expect(customFieldError({ ...field, label: ' ' }, fields)).toBe(
      'LABEL_REQUIRED'
    );
    expect(customFieldError({ ...field, key: '1a' }, fields)).toBe(
      'KEY_INVALID'
    );
    expect(customFieldError({ ...field, key: 'empresa' }, fields)).toBe(
      'KEY_TAKEN'
    );
    expect(customFieldError({ ...field, key: 'city' }, fields)).toBe(
      'KEY_TAKEN'
    );
    expect(
      customFieldError({ ...field, type: 'list', options: [' ', ''] }, fields)
    ).toBe('OPTIONS_REQUIRED');
  });

  it('sends clean fields to the server', () => {
    const payload = formFieldsPayload([
      {
        key: 'title',
        kind: 'standard',
        enabled: false,
        required: true,
        form_key: ' assunto ',
      },
      {
        key: 'plano',
        kind: 'custom',
        label: ' Plano ',
        type: 'list',
        options: ['A', ' A ', '', 'B'],
        enabled: true,
        required: true,
        form_key: '',
      },
    ]);

    expect(payload).toEqual([
      {
        key: 'title',
        kind: 'standard',
        enabled: false,
        required: false,
        form_key: 'assunto',
      },
      {
        key: 'plano',
        kind: 'custom',
        enabled: true,
        required: true,
        form_key: '',
        label: 'Plano',
        type: 'list',
        options: ['A', 'B'],
      },
    ]);
  });
});
