import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import LeadsViewToggle from '../LeadsViewToggle.vue';

const { push, route, view } = vi.hoisted(() => ({
  push: vi.fn(),
  route: { name: 'leads_dashboard_index', params: { accountId: 2 } },
  view: { setView: vi.fn() },
}));

vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({ push }),
}));
vi.mock('dashboard/composables/useLeadsView', () => ({
  useLeadsView: () => ({ isBoard: ref(false), setView: view.setView }),
}));

withFullI18n('pt_BR');

const pressed = wrapper =>
  wrapper
    .findAll('button')
    .filter(button => button.attributes('aria-pressed') === 'true')
    .map(button => button.attributes('data-testid'));

describe('LeadsViewToggle', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    route.name = 'leads_dashboard_index';
  });

  it('opens the company search from the list', async () => {
    const wrapper = mount(LeadsViewToggle);
    expect(pressed(wrapper)).toEqual(['leads-view-list']);

    const search = wrapper.get('[data-testid="leads-view-search"]');
    expect(search.attributes('aria-label')).toBe('Buscar empresas');
    // Written next to the icon, not only in a tooltip.
    expect(search.text()).toBe('Buscar empresas');
    expect(wrapper.get('[data-testid="leads-view-list"]').text()).toBe('');
    await search.trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: 'leads_company_search',
      params: { accountId: 2 },
    });
    expect(view.setView).not.toHaveBeenCalled();
  });

  it('only changes the view while already on the leads', async () => {
    const wrapper = mount(LeadsViewToggle);
    await wrapper.get('[data-testid="leads-view-board"]').trigger('click');

    expect(view.setView).toHaveBeenCalledWith('board');
    expect(push).not.toHaveBeenCalled();
  });

  it('goes back to the leads from the company search', async () => {
    route.name = 'leads_company_search';
    const wrapper = mount(LeadsViewToggle);
    expect(pressed(wrapper)).toEqual(['leads-view-search']);

    await wrapper.get('[data-testid="leads-view-board"]').trigger('click');

    expect(view.setView).toHaveBeenCalledWith('board');
    expect(push).toHaveBeenCalledWith({
      name: 'leads_dashboard_index',
      params: { accountId: 2 },
      query: { page: 1 },
    });
  });
});
