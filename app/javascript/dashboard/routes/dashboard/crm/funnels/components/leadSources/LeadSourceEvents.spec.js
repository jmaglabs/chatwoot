import { mount, RouterLinkStub } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import LeadSourceEvents from './LeadSourceEvents.vue';

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}) => ({ name, params }),
  }),
}));

const EVENTS = [
  {
    id: 3,
    status: 'rejected',
    error_code: 'missing_contact_data',
    created_at: '2026-12-16T10:00:00Z',
    contact: null,
    task: null,
  },
  {
    id: 2,
    status: 'accepted',
    error_code: null,
    created_at: '2026-12-16T09:00:00Z',
    contact: { id: 4, name: 'Maria Souza' },
    task: { id: 70, title: 'Lead: Maria Souza', funnel_id: 3 },
  },
  {
    id: 1,
    status: 'test',
    error_code: null,
    created_at: '2026-12-16T08:00:00Z',
    contact: { id: 5, name: 'Lead de teste' },
    task: { id: 71, title: 'Lead de teste', funnel_id: 3 },
  },
];

const mountEvents = props =>
  mount(LeadSourceEvents, {
    props,
    global: { stubs: { RouterLink: RouterLinkStub } },
  });

describe('LeadSourceEvents', () => {
  it('shows each delivery with a colored result and a plain explanation', () => {
    const wrapper = mountEvents({ events: EVENTS });
    const rows = wrapper.findAll('tbody tr');

    expect(rows[0].find('[data-tone]').attributes('data-tone')).toBe('failure');
    expect(rows[0].find('[data-detail]').text()).toBe(
      'CRM_LEAD_SOURCES.EVENTS.ERRORS.MISSING_CONTACT_DATA'
    );
    expect(rows[1].find('[data-tone]').attributes('data-tone')).toBe('success');
    expect(rows[1].text()).toContain('Maria Souza');
    expect(rows[2].find('[data-tone]').attributes('data-tone')).toBe('neutral');
    expect(rows[2].find('[data-tone]').text()).toBe(
      'CRM_LEAD_SOURCES.EVENTS.STATUS.TEST'
    );
  });

  it('links each delivery to its card', () => {
    const wrapper = mountEvents({ events: EVENTS });

    expect(wrapper.findAllComponents(RouterLinkStub)[0].props('to')).toEqual({
      name: 'crm_funnel_task',
      params: { funnelId: 3, taskId: 70 },
    });
  });

  it('never shows a technical code it does not know', () => {
    const wrapper = mountEvents({
      events: [{ ...EVENTS[0], error_code: 'something_internal' }],
    });

    expect(wrapper.find('[data-detail]').text()).toBe(
      'CRM_LEAD_SOURCES.EVENTS.ERRORS.UNKNOWN'
    );
    expect(wrapper.text()).not.toContain('something_internal');
  });

  it('lists the fields a refused lead missed', () => {
    const i18n = createI18n({
      legacy: false,
      locale: 'pt_BR',
      messages: {
        pt_BR: {
          CRM_LEAD_SOURCES: {
            EVENTS: {
              ERRORS: { MISSING_REQUIRED_FIELDS: 'Faltaram: {fields}.' },
            },
          },
        },
      },
    });
    const wrapper = mount(LeadSourceEvents, {
      props: {
        events: [
          {
            ...EVENTS[0],
            error_code: 'missing_required_fields',
            error_fields: ['nome', 'empresa'],
          },
        ],
      },
      global: { plugins: [i18n], stubs: { RouterLink: RouterLinkStub } },
    });

    expect(wrapper.find('[data-detail]').text()).toBe(
      'Faltaram: nome, empresa.'
    );
  });

  it('says when nothing was received yet', () => {
    const wrapper = mountEvents({ events: [] });

    expect(wrapper.text()).toContain('CRM_LEAD_SOURCES.EVENTS.EMPTY');
  });
});
