import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LgpdAPI from 'dashboard/api/lgpd';
import ContactAPI from 'dashboard/api/contacts';
import PrivacyPage from '../Index.vue';

// Real pt-BR messages: also proves every text of the page exists.
withFullI18n('pt_BR');

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/lgpd', () => ({
  default: {
    getRequests: vi.fn(),
    createRequest: vi.fn(),
    updateRequest: vi.fn(),
    getAnonymizations: vi.fn(),
  },
}));
vi.mock('dashboard/api/contacts', () => ({ default: { search: vi.fn() } }));
vi.mock('../../SettingsLayout.vue', () => ({
  default: {
    template: '<div><slot name="header" /><slot name="body" /></div>',
  },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: { props: ['title'], template: '<h1>{{ title }}</h1>' },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description', 'confirmButtonLabel'],
    emits: ['confirm', 'close'],
    data: () => ({ isOpen: false }),
    methods: {
      open() {
        this.isOpen = true;
      },
      close() {
        this.isOpen = false;
      },
    },
    template:
      '<div v-if="isOpen" class="dialog"><p class="dialog-title">{{ title }}</p><p class="dialog-description">{{ description }}</p><slot /><button class="dialog-confirm" @click="$emit(\'confirm\')">{{ confirmButtonLabel }}</button></div>',
  },
}));

const request = (overrides = {}) => ({
  id: 1,
  kind: 'access',
  status: 'open',
  received_on: '2026-12-10',
  due_on: '2026-12-25',
  days_left: 5,
  closed_at: null,
  notes: null,
  contact: null,
  ...overrides,
});

const mountPage = async () => {
  const wrapper = mount(PrivacyPage, {
    global: {
      stubs: { Spinner: true, Icon: true, 'router-link': RouterLinkStub },
    },
  });
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);
// The test id lands on the input itself or on its wrapper.
const inputOf = (wrapper, id) => {
  const element = byTestId(wrapper, id);
  return element.element.tagName === 'INPUT' ? element : element.get('input');
};

describe('Privacidade (LGPD) page', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    LgpdAPI.getRequests.mockResolvedValue({
      data: { payload: [], open_count: 0, overdue_count: 0 },
    });
    LgpdAPI.getAnonymizations.mockResolvedValue({
      data: { payload: [], done_count: 0 },
    });
  });

  it('lists the requests with the deadline of each one', async () => {
    LgpdAPI.getRequests.mockResolvedValue({
      data: {
        payload: [
          request({ id: 1, days_left: -2, kind: 'anonymization' }),
          request({ id: 2, days_left: 1, contact: { id: 9, name: 'Ana' } }),
          request({
            id: 3,
            status: 'done',
            days_left: null,
            closed_at: 1797000000,
            contact: { id: 7, name: 'Contato', anonymized: true },
          }),
        ],
        open_count: 2,
        overdue_count: 1,
      },
    });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'lgpd-requests-summary').text()).toBe(
      '2 pedidos em aberto. 1 passou do prazo.'
    );
    const rows = wrapper.findAll('[data-testid="lgpd-request-row"]');
    expect(rows[0].text()).toContain('Exclusão ou anonimização · Em aberto');
    expect(rows[0].text()).toContain('Atrasado 2 dias.');
    expect(rows[1].text()).toContain('Falta 1 dia.');
    expect(rows[1].text()).toContain('Ana');
    expect(rows[2].text()).toContain('Contato #7 (anonimizado)');
    expect(rows[2].text()).toContain('Encerrado em');
  });

  it('creates a request linked to a contact found by search', async () => {
    vi.useFakeTimers();
    ContactAPI.search.mockResolvedValue({
      data: { payload: [{ id: 15, name: 'Bia Teste' }] },
    });
    LgpdAPI.createRequest.mockResolvedValue({ data: {} });
    const wrapper = await mountPage();

    await byTestId(wrapper, 'lgpd-request-new').trigger('click');
    await inputOf(wrapper, 'lgpd-request-contact-search').setValue('Bia');
    await vi.advanceTimersByTimeAsync(300);
    await flushPromises();
    await wrapper
      .get('[data-testid="lgpd-request-contact-results"] button')
      .trigger('click');
    await wrapper.get('.dialog-confirm').trigger('click');
    await flushPromises();
    vi.useRealTimers();

    expect(ContactAPI.search).toHaveBeenCalledWith('Bia');
    expect(LgpdAPI.createRequest).toHaveBeenCalledWith(
      expect.objectContaining({ kind: 'access', contact_id: 15 })
    );
    expect(LgpdAPI.getRequests).toHaveBeenCalledTimes(2);
  });

  it('shows the anonymized contacts without personal data', async () => {
    LgpdAPI.getAnonymizations.mockResolvedValue({
      data: {
        payload: [
          {
            id: 1,
            contact_id: 5,
            source: 'retention',
            status: 'done',
            reason: null,
            created_at: 1797000000,
          },
          {
            id: 2,
            contact_id: 6,
            source: 'manual',
            status: 'failed',
            reason: 'Pedido do titular',
            requested_by: { id: 1, name: 'Admin' },
            created_at: 1797000000,
          },
        ],
        done_count: 1,
      },
    });
    const wrapper = await mountPage();
    const text = byTestId(wrapper, 'lgpd-anonymizations').text();

    expect(text).toContain('1 contato anonimizado.');
    expect(text).toContain('Contato #5');
    expect(text).toContain('Retenção automática');
    expect(text).toContain('Falhou, tente de novo no contato');
    expect(text).toContain('Motivo: Pedido do titular');
  });

  it('links to the exports and lists what stays outside', async () => {
    const wrapper = await mountPage();
    const link = wrapper.findComponent(RouterLinkStub);

    expect(link.props('to')).toEqual(
      expect.objectContaining({
        name: 'settings_data_imports',
        query: { tab: 'export' },
      })
    );
    expect(wrapper.text()).toContain('Ver exportações');
    expect(wrapper.text()).toContain('Twilio');
  });
});
