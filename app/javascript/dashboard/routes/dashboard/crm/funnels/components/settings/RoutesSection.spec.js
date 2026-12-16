import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { useAlert } from 'dashboard/composables';
import RoutesSection from './RoutesSection.vue';
import {
  NO_VALUE,
  ROUTABLE_EVENTS,
  ROUTABLE_EVENTS_COMING_SOON,
} from '../../helpers/constants';

vi.mock('dashboard/api/crmFunnels', () => ({
  default: { update: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

enableAutoUnmount(afterEach);

const STAGES = [
  { id: 31, name: 'Novo lead', kind: 'open' },
  { id: 32, name: 'Em conversa', kind: 'open' },
  { id: 33, name: 'Ganho', kind: 'won' },
];

const buildFunnel = (attributes = {}) => ({
  id: 3,
  name: 'Vendas',
  stages: STAGES,
  event_routes: {},
  ...attributes,
});

const mountSection = (funnel = buildFunnel()) =>
  mount(RoutesSection, { props: { funnel } });

const selectFor = (wrapper, event) =>
  wrapper.find(`[data-event="${event}"] select`);

describe('RoutesSection', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('lists every event with an empty stage select', () => {
    const wrapper = mountSection();

    expect(
      wrapper.findAll('[data-event]').map(row => row.attributes('data-event'))
    ).toEqual(ROUTABLE_EVENTS);
    ROUTABLE_EVENTS.forEach(event => {
      expect(selectFor(wrapper, event).element.value).toBe('');
    });
    const options = selectFor(wrapper, 'customer_replied').findAll('option');
    expect(options.map(option => option.text())).toEqual([
      'CRM_FUNNELS.SELECT_PLACEHOLDER',
      'CRM_FUNNELS.SETTINGS.ROUTES.DO_NOTHING',
      'Novo lead',
      'Em conversa',
      'Ganho',
    ]);
  });

  it('marks the events that nothing sends yet', () => {
    const wrapper = mountSection();

    ROUTABLE_EVENTS.forEach(event => {
      const row = wrapper.find(`[data-event="${event}"]`);
      expect(
        row.text().includes('CRM_FUNNELS.SETTINGS.ROUTES.COMING_SOON')
      ).toBe(ROUTABLE_EVENTS_COMING_SOON.includes(event));
    });
  });

  it('shows the saved routes', () => {
    const wrapper = mountSection(
      buildFunnel({ event_routes: { customer_replied: 32, case_opened: 33 } })
    );

    expect(selectFor(wrapper, 'customer_replied').element.value).toBe('32');
    expect(selectFor(wrapper, 'case_opened').element.value).toBe('33');
    expect(selectFor(wrapper, 'lead_received').element.value).toBe('');
  });

  it('saves only the events with a stage', async () => {
    const saved = buildFunnel({ event_routes: { customer_replied: 32 } });
    CrmFunnelsAPI.update.mockResolvedValue({ data: saved });
    const wrapper = mountSection(
      buildFunnel({ event_routes: { case_opened: 33 } })
    );

    await selectFor(wrapper, 'customer_replied').setValue('32');
    await selectFor(wrapper, 'case_opened').setValue(NO_VALUE);
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(CrmFunnelsAPI.update).toHaveBeenCalledWith(3, {
      event_routes: { customer_replied: 32 },
    });
    expect(wrapper.emitted('updated')[0]).toEqual([saved]);
    expect(useAlert).toHaveBeenCalledWith('CRM_FUNNELS.SETTINGS.ROUTES.SAVED');
    expect(selectFor(wrapper, 'case_opened').element.value).toBe('');
  });

  it('shows the server message when saving fails', async () => {
    CrmFunnelsAPI.update.mockRejectedValue({
      response: {
        data: { message: 'Cada evento precisa levar a uma etapa deste funil.' },
      },
    });
    const wrapper = mountSection();

    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Cada evento precisa levar a uma etapa deste funil.'
    );
    expect(wrapper.emitted('updated')).toBeUndefined();
  });

  it('explains when the funnel has no stages', () => {
    const wrapper = mountSection(buildFunnel({ stages: [] }));

    expect(wrapper.text()).toContain('CRM_FUNNELS.SETTINGS.ROUTES.NO_STAGES');
    expect(wrapper.find('select').exists()).toBe(false);
  });
});
