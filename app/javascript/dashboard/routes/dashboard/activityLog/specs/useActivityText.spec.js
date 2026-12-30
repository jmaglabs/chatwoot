import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import { countedEvents, useActivityText } from '../useActivityText';

withFullI18n('pt_BR');
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));

const person = { type: 'person', id: 4, name: 'Ana Exemplo' };
const ai = { type: 'ai', id: 9, name: 'Agente de Vendas' };
const event = (kind, data = {}, extra = {}) => ({
  id: `${kind}-1`,
  type: 'service',
  kind,
  at: '2026-12-28T15:00:00Z',
  actor: person,
  data,
  ...extra,
});
const place = {
  conversation_id: 12,
  contact_name: 'Cliente Exemplo',
  inbox_name: 'Loja',
};

let describeRow;
beforeEach(() => {
  mount(
    {
      setup() {
        describeRow = useActivityText().describe;
        return () => null;
      },
    },
    {
      global: {
        plugins: [
          createStore({
            getters: {
              'agents/getAgents': () => [{ id: 4, name: 'Ana Exemplo' }],
              'customRole/getCustomRoles': () => [],
            },
          }),
        ],
      },
    }
  );
});

describe('countedEvents', () => {
  it('tells rows of the same person in the same place in one line', () => {
    const rows = [
      event('message_sent', place),
      event('message_sent', place),
      event('message_sent', { ...place, conversation_id: 13 }),
      event('message_sent', place, { actor: ai }),
      event('case_opened', place),
      event('case_opened', place),
    ];
    expect(countedEvents(rows).map(({ count }) => count)).toEqual([
      2, 1, 1, 1, 1,
    ]);
  });
});

describe('a row of the activity log', () => {
  it('tells what a person did, where, with a link', () => {
    expect(
      describeRow({ ...event('message_sent', place), count: 3 })
    ).toMatchObject({
      name: 'Ana Exemplo',
      tag: '',
      title: 'Enviou 3 mensagens ao cliente',
      details: ['Conversa #12', 'Cliente Exemplo', 'Loja'],
      link: { name: 'inbox_conversation', params: { conversation_id: 12 } },
      failed: false,
      ratings: null,
    });
  });

  it('says it was the AI or an automation', () => {
    expect(
      describeRow(event('ai_replied', place, { actor: ai }))
    ).toMatchObject({ name: 'Agente de Vendas', tag: 'IA' });
    expect(
      describeRow(event('ai_replied', place, { actor: { type: 'ai' } }))
    ).toMatchObject({ name: 'IA', tag: '' });
    expect(
      describeRow(
        event(
          'comment_automation',
          { name: 'Promo', inbox_name: 'Insta' },
          {
            type: 'social',
            actor: { type: 'automation', name: null },
          }
        )
      )
    ).toMatchObject({
      name: 'Automação',
      tag: '',
      details: ['automação Promo', 'Insta'],
    });
  });

  it.each([
    ['inbound', 'completed', 'Atendeu uma ligação'],
    ['outbound', 'completed', 'Fez uma ligação'],
    ['inbound', 'missed', 'Ligação perdida'],
    ['outbound', 'missed', 'Ligou e ninguém atendeu'],
  ])('tells a call: %s %s', (direction, status, title) => {
    const row = describeRow(
      event(
        'call',
        {
          channel: 'whatsapp',
          call_id: 7,
          display_id: 44,
          direction,
          status,
          duration_seconds: 65,
          contact_name: 'Cliente Exemplo',
        },
        { type: 'calls' }
      )
    );
    expect(row.title).toBe(title);
    expect(row.link).toMatchObject({
      name: 'call_log',
      query: { search: '#44' },
    });
    expect(row.details).toHaveLength(status === 'completed' ? 3 : 2);
  });

  it('links the ratings the AI gave on a day', () => {
    const row = describeRow(
      event(
        'ai_background',
        {
          work: 'daily_audit',
          status: 'ok',
          conversations: 100,
          calls: 1,
          date: '2026-12-28',
        },
        { type: 'ai_work', actor: { type: 'ai' } }
      )
    );
    expect(row.title).toBe('Avaliou 100 conversas e 1 ligação de 28/12');
    expect(row.ratings).toMatchObject({
      name: 'activity_log_ratings',
      query: { de: '2026-12-28', ate: '2026-12-28' },
    });
  });

  it('marks what failed', () => {
    const row = describeRow(
      event(
        'ai_background',
        { work: 'daily_audit', status: 'error' },
        { type: 'ai_work', actor: { type: 'ai' } }
      )
    );
    expect(row).toMatchObject({ failed: true, details: ['Falhou'] });
    expect(row.ratings).toBeNull();
  });

  it('does not repeat the name in a text that starts with it', () => {
    expect(
      describeRow(
        event('conversation_event', {
          ...place,
          text: 'Ana Exemplo encerrou a conversa',
        })
      ).title
    ).toBe('Encerrou a conversa');
    expect(
      describeRow(
        event(
          'audit',
          {
            audit: {
              auditable_type: 'Inbox',
              auditable_id: 3,
              action: 'create',
              user_id: 4,
              audited_changes: { name: 'Loja' },
            },
          },
          { type: 'settings' }
        )
      ).title
    ).toMatch(/^Criou /);
  });

  it('says what was changed or deleted in the account, by name', () => {
    const row = audit =>
      describeRow(
        event(
          'audit',
          {
            audit: {
              auditable_id: 3,
              user_id: 4,
              user_name: 'Ana Exemplo',
              audited_changes: {},
              names: {},
              ...audit,
            },
          },
          { type: 'settings' }
        )
      );

    expect(
      row({
        auditable_type: 'Label',
        action: 'destroy',
        names: { record: 'vip' },
        remote_address: '198.51.100.7',
      })
    ).toMatchObject({
      title: 'Excluiu a etiqueta vip',
      icon: 'i-lucide-trash-2',
      details: ['198.51.100.7'],
      link: null,
    });
    expect(
      row({
        auditable_type: 'Contact',
        action: 'update',
        auditable: { id: 3 },
        audited_changes: { fields: ['name', 'phone_number', 'outra'] },
        names: { record: 'Maria' },
      })
    ).toMatchObject({
      title: 'Alterou o contato Maria',
      details: ['Mudou: nome, telefone'],
      link: { name: 'contacts_edit', params: { contactId: 3 } },
    });
    const profile = changes =>
      row({
        auditable_type: 'GoogleBusinessProfile',
        action: 'update',
        audited_changes: { fields: ['title'], ...changes },
        names: { record: 'Loja Exemplo' },
      }).details;
    expect(profile({})).toHaveLength(1);
    expect(profile({ confirmed: false })).toEqual([
      ...profile({}),
      'o Google não confirmou',
    ]);
    expect(row({ auditable_type: 'Contact', action: 'destroy' })).toMatchObject(
      { title: 'Excluiu o contato #3', link: null }
    );
    expect(row({ auditable_type: 'Account', action: 'update' }).title).toBe(
      'Alterou as configurações da conta'
    );
    expect(row({ auditable_type: 'Novo', action: 'destroy' }).title).toBe(
      'Excluiu um registro #3'
    );
  });

  it('keeps a kind it does not know in the list', () => {
    expect(describeRow(event('something_new')).title).toBe('Outra atividade');
  });

  it('tells what was done with a Google review, and when Google did not confirm', () => {
    const row = (kind, confirmed) =>
      describeRow(
        event(
          kind,
          { profile_title: 'Loja Exemplo', confirmed },
          { type: 'social' }
        )
      );

    expect(row('google_review_replied', true)).toMatchObject({
      title: 'Respondeu uma avaliação do Google',
      details: ['Loja Exemplo'],
      link: { name: 'google_business_reviews' },
    });
    expect(row('google_review_edited', true).title).toBe(
      'Editou a resposta de uma avaliação do Google'
    );
    expect(row('google_review_approved', true).title).toBe(
      'Aprovou a resposta da IA a uma avaliação do Google'
    );
    expect(row('google_review_refused', true).title).toBe(
      'Recusou a resposta da IA a uma avaliação do Google'
    );
    expect(row('google_review_deleted', false)).toMatchObject({
      title: 'Apagou a resposta de uma avaliação do Google',
      details: ['Loja Exemplo', 'o Google não confirmou'],
    });
  });
});
