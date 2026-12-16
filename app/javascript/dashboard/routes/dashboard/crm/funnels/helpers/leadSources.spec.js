import {
  assignableAgents,
  curlExample,
  eventTone,
  htmlFormExample,
  leadSourceInboxes,
} from './leadSources';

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

  it('builds an HTML form posting to the address', () => {
    const html = htmlFormExample('https://app.example.com/crm/leads/abc', {
      name: 'Nome',
      email: 'E-mail',
      phone: 'Telefone',
      notes: 'Mensagem',
      submit: 'Enviar',
    });

    expect(html).toContain(
      '<form action="https://app.example.com/crm/leads/abc" method="post">'
    );
    expect(html).toContain('name="telefone"');
    expect(html).toContain('<button type="submit">Enviar</button>');
  });
});
