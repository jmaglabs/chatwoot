import { flushPromises, mount } from '@vue/test-utils';
import { createRouter, createMemoryHistory } from 'vue-router';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import ContactAPI from 'dashboard/api/contacts';
import BulkOperationsAPI from 'dashboard/api/bulkOperations';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { isAllowed } from 'dashboard/helper/permissionsHelper';
import contacts from 'dashboard/store/modules/contacts';
import { routes as contactRoutes } from '../routes';
import ContactsIndex from './ContactsIndex.vue';
import LeadsIndex from './LeadsIndex.vue';

withFullI18n();
vi.mock('dashboard/composables/usePolicy');

const segment = (id, name, operator) => ({
  id,
  name,
  query: {
    payload: [
      {
        attribute_key: 'contract_count',
        filter_operator: operator,
        values: ['12'],
      },
    ],
  },
});
const validSegment = segment(1, 'Matching Twelve', 'equal_to');
const invalidSegment = segment(2, 'Legacy Contains', 'contains');

const contact = (id, name, attributes = {}) => ({
  id,
  name,
  labels: [],
  additional_attributes: {},
  situations: { online: 'online', offline: 'inactive' },
  ...attributes,
});
const answer = (payload, count = payload.length) => ({
  data: { payload, meta: { count, current_page: 1 } },
});
const matchingContacts = answer([contact(1, 'Twelve Contracts')]);

const ROUTES = [
  ['/contacts', 'contacts_dashboard_index', ContactsIndex],
  ['/contacts/labels/:label', 'contacts_dashboard_labels_index', ContactsIndex],
  [
    '/contacts/segments/:segmentId',
    'contacts_dashboard_segments_index',
    ContactsIndex,
  ],
  ['/leads', 'leads_dashboard_index', LeadsIndex],
  ['/contacts/ai-blocked', 'contacts_dashboard_ai_blocked', ContactsIndex],
  ['/contacts/:contactId', 'contacts_edit', { template: '<div />' }],
  [
    '/contacts/labels/:label/:contactId',
    'contacts_edit_label',
    { template: '<div />' },
  ],
  [
    '/contacts/segments/:segmentId/:contactId',
    'contacts_edit_segment',
    { template: '<div />' },
  ],
].map(([path, name, component]) => ({ path, name, component }));

describe('ContactsIndex', () => {
  let wrapper;
  let router;

  const visit = async (address, { permissions = ['administrator'] } = {}) => {
    const checkPermissions = wanted =>
      wanted.some(permission => permissions.includes(permission));
    usePolicy.mockReturnValue({
      can: permission => isAllowed(permission, permissions),
      shouldShow: (_, wanted) => checkPermissions(wanted),
    });
    router = createRouter({ history: createMemoryHistory(), routes: ROUTES });
    const store = createStore({
      getters: { getUISettings: () => ({}) },
      modules: {
        contacts: { ...contacts, state: () => structuredClone(contacts.state) },
        labels: { namespaced: true, getters: { getLabels: () => [] } },
        customViews: {
          namespaced: true,
          getters: {
            getUIFlags: () => ({ isFetching: false }),
            getContactCustomViews: () => [validSegment, invalidSegment],
          },
          actions: { get: vi.fn() },
        },
      },
    });
    await router.push(address);
    const { component } = ROUTES.find(
      ({ name }) => name === router.currentRoute.value.name
    );
    wrapper = mount(component, {
      global: {
        plugins: [router, store],
        stubs: {
          ContactListHeaderWrapper: true,
          ContactsActiveFiltersPreview: true,
          ContactEmptyState: true,
          EditContactDialog: true,
          ComposeConversation: true,
          BulkOperationDialog: {
            template: '<div />',
            methods: {
              start(options) {
                this.$emit('started', options);
              },
            },
          },
        },
      },
    });
    await flushPromises();
    return wrapper;
  };

  const header = () =>
    wrapper.findComponent({ name: 'ContactListHeaderWrapper' });
  const button = text =>
    wrapper.findAll('button').find(item => item.text().includes(text));
  const started = () =>
    wrapper
      .findComponent(ContactsIndex)
      .findComponent({ ref: 'operationRef' })
      .emitted('started');
  const mark = async (index, checked = true) => {
    await wrapper.findAll('input[type="checkbox"]')[index].setValue(checked);
  };

  afterEach(() => {
    wrapper?.unmount();
    vi.restoreAllMocks();
  });

  describe('saved segments', () => {
    it('shows a rejected segment without the previous contacts or count and recovers on navigation', async () => {
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValueOnce(matchingContacts)
        .mockRejectedValueOnce({ response: { status: 422 } })
        .mockResolvedValueOnce(matchingContacts);
      await visit('/contacts/segments/1');

      expect(list.mock.calls[0][0].queryPayload).toEqual(validSegment.query);
      expect(wrapper.text()).toContain('Twelve Contracts');
      expect(wrapper.get('footer').text()).toContain(
        'Showing 1 - 1 of 1 contact'
      );

      await router.push('/contacts/segments/2');
      await flushPromises();

      expect(wrapper.get('[role="alert"]').text()).toContain(
        'This segment has an invalid filter. Edit the segment to fix it.'
      );
      expect(wrapper.text()).not.toContain('Twelve Contracts');
      expect(wrapper.find('footer').exists()).toBe(false);
      expect(header().exists()).toBe(true);

      await router.push('/contacts/segments/1');
      await flushPromises();

      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
      expect(wrapper.text()).toContain('Twelve Contracts');
    });

    it('keeps the current results when a previous segment request fails after navigation', async () => {
      const previousRequest = Promise.withResolvers();
      vi.spyOn(ContactAPI, 'list')
        .mockReturnValueOnce(previousRequest.promise)
        .mockResolvedValueOnce(matchingContacts);
      await visit('/contacts/segments/2');

      await router.push('/contacts/segments/1');
      await flushPromises();
      previousRequest.reject({ response: { status: 422 } });
      await flushPromises();

      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
      expect(wrapper.text()).toContain('Twelve Contracts');
      expect(wrapper.get('footer').text()).toContain(
        'Showing 1 - 1 of 1 contact'
      );
    });

    it('says that a segment no longer exists instead of loading forever', async () => {
      const list = vi.spyOn(ContactAPI, 'list');
      await visit('/contacts/segments/99');

      expect(list).not.toHaveBeenCalled();
      expect(wrapper.get('[role="alert"]').text()).toContain(
        'This segment no longer exists.'
      );
    });
  });

  describe('filters in the address', () => {
    it('combines label, search, situation and page', async () => {
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValue(answer([contact(1, 'Ana')], 30));
      await visit('/contacts/labels/vip?search=ana&situation=inactive&page=2');

      expect(list.mock.calls[0][0]).toEqual({
        labels: ['vip'],
        q: 'ana',
        situation: 'inactive',
        page: 2,
        per_page: 25,
        sort: '-last_activity_at',
      });
      expect(wrapper.get('footer').text()).toContain(
        'Showing 26 - 30 of 30 contacts'
      );
    });

    it('goes back to the first page and drops the marks with another situation', async () => {
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValue(answer([contact(1, 'Ana')], 30));
      await visit('/contacts?page=2');
      await mark(1);
      expect(wrapper.text()).toContain('1 selected');

      await button('Inactive').trigger('click');
      await flushPromises();

      expect(router.currentRoute.value.query).toEqual({
        situation: 'inactive',
      });
      expect(list.mock.lastCall[0]).toMatchObject({
        page: 1,
        situation: 'inactive',
      });
      expect(wrapper.text()).not.toContain('1 selected');
    });

    it('opens the last page when the current one became empty', async () => {
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValueOnce(answer([], 30))
        .mockResolvedValue(answer([contact(1, 'Ana')], 30));
      await visit('/contacts?page=3');

      expect(list.mock.lastCall[0].page).toBe(2);
      expect(wrapper.text()).toContain('Ana');
    });

    it('offers to clear a filter without results', async () => {
      const list = vi.spyOn(ContactAPI, 'list').mockResolvedValue(answer([]));
      await visit('/contacts?situation=blocked&search=x');

      expect(wrapper.find('footer').exists()).toBe(false);
      await button('Clear search and filters').trigger('click');
      await flushPromises();
      expect(router.currentRoute.value.query).toEqual({});
      expect(list.mock.lastCall[0]).not.toHaveProperty('situation');
    });

    it('sorts by the column that was clicked', async () => {
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValue(matchingContacts);
      await visit('/contacts');
      const column = wrapper
        .findAll('th')
        .find(item => item.text().includes('Name'));
      await column.get('button').trigger('click');
      await flushPromises();
      expect(list.mock.lastCall[0].sort).toBe('name');
      expect(column.attributes('aria-sort')).toBe('ascending');
      await column.get('button').trigger('click');
      await flushPromises();
      expect(list.mock.lastCall[0].sort).toBe('-name');
    });
  });

  describe('rows', () => {
    it('says the situation in words, following presence', async () => {
      vi.spyOn(ContactAPI, 'list').mockResolvedValue(
        answer([
          contact(1, 'Ana', { availability_status: 'online' }),
          contact(2, 'Bia', { availability_status: 'offline' }),
          contact(3, 'Caio', {
            situations: { online: 'blocked', offline: 'blocked' },
          }),
        ])
      );
      await visit('/contacts');
      const rows = wrapper.findAll('tbody tr').map(row => row.text());

      expect(rows[0]).toContain('Online now');
      expect(rows[1]).toContain('Inactive');
      expect(rows[2]).toContain('Blocked');
    });

    it('opens the contact, but not from the checkbox', async () => {
      vi.spyOn(ContactAPI, 'list').mockResolvedValue(
        answer([contact(7, 'Ana')])
      );
      await visit('/contacts/labels/vip?page=1');
      const push = vi.spyOn(router, 'push');
      await wrapper.get('tbody input[type="checkbox"]').trigger('click');
      expect(push).not.toHaveBeenCalled();

      await wrapper.get('tbody td:nth-child(3)').trigger('click');
      expect(push.mock.lastCall[0]).toMatchObject({
        name: 'contacts_edit_label',
        params: { contactId: 7, label: 'vip' },
      });
    });
  });

  describe('marked rows', () => {
    it('keeps the marks from page to page and deletes only those', async () => {
      vi.spyOn(ContactAPI, 'list')
        .mockResolvedValueOnce(answer([contact(1, 'Ana')], 30))
        .mockResolvedValue(answer([contact(2, 'Bia')], 30));
      await visit('/contacts');
      await mark(1);
      await router.push('/contacts?page=2');
      await flushPromises();
      await mark(1);

      expect(wrapper.text()).toContain('2 selected');
      await button('Delete').trigger('click');
      expect(started()[0]).toEqual([{ action: 'delete', ids: [1, 2] }]);
    });

    it('lists only the contacts with the AI blocked, also for the bulk actions', async () => {
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValue(answer([contact(1, 'Ana')], 30));
      await visit('/contacts/ai-blocked');

      expect(list.mock.calls[0][0]).toMatchObject({
        ai_blocked: true,
        page: 1,
      });
      expect(header().props('headerTitle')).toBe(
        'Contacts with the AI blocked'
      );
      await mark(0);
      await button('Select all 30 in this filter').trigger('click');
      await button('Delete').trigger('click');
      expect(started()[0][0].filters).toEqual({ ai_blocked: true });
    });

    it('sends the filters, not the ids, for everything in the filter', async () => {
      vi.spyOn(ContactAPI, 'list').mockResolvedValue(
        answer([contact(1, 'Ana')], 30)
      );
      await visit('/contacts/labels/vip?situation=inactive&search=a');
      await mark(0);
      await button('Select all 30 in this filter').trigger('click');

      expect(wrapper.text()).toContain('30 selected');
      await button('Delete').trigger('click');
      expect(started()[0]).toEqual([
        {
          action: 'delete',
          filters: { labels: ['vip'], q: 'a', situation: 'inactive' },
        },
      ]);
    });

    it('does not offer to delete to an agent', async () => {
      vi.spyOn(ContactAPI, 'list').mockResolvedValue(matchingContacts);
      const select = vi.spyOn(BulkOperationsAPI, 'select');
      await visit('/contacts', { permissions: ['agent'] });
      await mark(1);

      expect(button('Add label')).toBeTruthy();
      expect(button('Delete')).toBeUndefined();
      expect(select).not.toHaveBeenCalled();
    });
  });

  describe('leads', () => {
    it('lists only the open leads, the newest marks first', async () => {
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValue(matchingContacts);
      await visit('/leads');

      expect(list.mock.calls[0][0]).toEqual({
        leads: true,
        lead_status: 'open',
        page: 1,
        per_page: 25,
        sort: '-lead_marked_at',
      });
      expect(wrapper.text()).toContain('Twelve Contracts');
      expect(header().props()).toMatchObject({
        headerTitle: 'Leads',
        isLeadsView: true,
      });
    });

    const lead = (id, name) =>
      contact(id, name, {
        lead_mark: {
          origin: 'manual',
          marked_at: '2026-12-16T12:00:00Z',
          status: 'new',
        },
      });
    const leadsAnswer = (payload, counts = {}) => ({
      data: {
        payload,
        meta: { count: payload.length, current_page: 1, lead_counts: counts },
      },
    });
    const option = text =>
      [...document.querySelectorAll('[role="menu"] button')].find(item =>
        item.textContent.includes(text)
      );
    const choose = async (testId, text) => {
      await wrapper.get(`[data-testid="${testId}"]`).trigger('click');
      await flushPromises();
      option(text).click();
      await flushPromises();
    };

    it('shows the counts and filters by temperature and by situation', async () => {
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValue(
          leadsAnswer([lead(1, 'Ana')], { open: 1234, hot: 7, customer: 5 })
        );
      await visit('/leads');
      expect(button('Open').text()).toContain('1,234');

      await button('Hot').trigger('click');
      await flushPromises();
      expect(list.mock.lastCall[0]).toMatchObject({
        lead_status: 'open',
        lead_temperature: 'hot',
      });

      await button('Customers').trigger('click');
      await flushPromises();
      expect(list.mock.lastCall[0]).toMatchObject({ lead_status: 'customer' });
      expect(list.mock.lastCall[0]).not.toHaveProperty('lead_temperature');
    });

    it('shows the open value with the currency and the owner', async () => {
      const row = lead(1, 'Ana');
      row.lead_mark.open_value_cents = 189000;
      row.lead_mark.owner = { id: 3, available_name: 'Bia Souza' };
      vi.spyOn(ContactAPI, 'list').mockResolvedValue(leadsAnswer([row]));
      await visit('/leads');

      expect(wrapper.get('tbody tr').text()).toMatch(/R\$\s?1,890\.00/);
      expect(wrapper.get('tbody tr').text()).toContain('Bia Souza');
    });

    it('changes the situation of a lead on its row and loads the list again', async () => {
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValue(leadsAnswer([lead(1, 'Ana')]));
      const update = vi
        .spyOn(ContactAPI, 'updateLead')
        .mockResolvedValue({ data: { status: 'qualified' } });
      await visit('/leads');
      await choose('lead-status-picker', 'Qualified');

      expect(update).toHaveBeenCalledWith(1, { status: 'qualified' });
      expect(list).toHaveBeenCalledTimes(2);
    });

    it('changes the temperature of the marked leads together', async () => {
      vi.spyOn(ContactAPI, 'list').mockResolvedValue(
        leadsAnswer([lead(1, 'Ana'), lead(2, 'Bia')])
      );
      await visit('/leads');
      await mark(1);
      await mark(2);
      await choose('bulk-lead-temperature', 'Not set');

      expect(started()[0]).toEqual([
        {
          action: 'set_lead_temperature',
          labels: undefined,
          values: { value: '' },
          valueName: 'Not set',
          ids: [1, 2],
        },
      ]);
    });

    it('only shows the situation and temperature to who cannot edit contacts', async () => {
      vi.spyOn(ContactAPI, 'list').mockResolvedValue(
        leadsAnswer([lead(1, 'Ana')])
      );
      await visit('/leads', {
        permissions: ['contact_view', 'contact_export'],
      });
      await mark(1);

      expect(wrapper.get('tbody tr').text()).toContain('New');
      expect(wrapper.find('[data-testid$="-picker"]').exists()).toBe(false);
      expect(wrapper.find('[data-testid^="bulk-lead-"]').exists()).toBe(false);
    });

    it('still offers the tabs when every lead is already a customer', async () => {
      vi.spyOn(ContactAPI, 'list').mockResolvedValue(
        leadsAnswer([], { open: 0, customer: 3, lost: 0 })
      );
      await visit('/leads');
      expect(wrapper.text()).not.toContain('No leads yet');
      expect(button('Customers').text()).toContain('3');
    });

    it('filters by origin and next step from the address and shows the next step', async () => {
      const late = contact(3, 'Bia', {
        lead_mark: {
          origin: 'prospector',
          marked_at: '2026-12-16T12:00:00Z',
          status: 'contacted',
          next_step: 'Ligar de volta',
          next_step_at: '2026-12-18T15:00:00Z',
          next_step_overdue: true,
        },
      });
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValue(leadsAnswer([late], { open: 1, overdue: 1 }));
      await visit('/leads?origin=prospector&next_step=someday');

      expect(list.mock.calls[0][0]).toMatchObject({
        lead_origin: 'prospector',
      });
      expect(list.mock.calls[0][0]).not.toHaveProperty('lead_next_step');
      expect(wrapper.get('[data-testid="lead-next-step"]').text()).toContain(
        'Ligar de volta'
      );

      await wrapper.get('[data-testid="lead-filter-overdue"]').trigger('click');
      await flushPromises();
      expect(router.currentRoute.value.query).toMatchObject({
        origin: 'prospector',
        next_step: 'overdue',
      });
      expect(list.mock.lastCall[0]).toMatchObject({
        lead_origin: 'prospector',
        lead_next_step: 'overdue',
        page: 1,
      });

      await wrapper
        .get('[data-testid="lead-filter-origin"] select')
        .setValue('');
      await flushPromises();
      expect(router.currentRoute.value.query.origin).toBeUndefined();
      expect(list.mock.lastCall[0]).not.toHaveProperty('lead_origin');
    });

    it('searches only among the leads', async () => {
      const list = vi
        .spyOn(ContactAPI, 'list')
        .mockResolvedValue(matchingContacts);
      await visit('/leads?search=ana');

      expect(list.mock.calls[0][0]).toMatchObject({ leads: true, q: 'ana' });
    });

    it('explains how a contact becomes a lead when there are none', async () => {
      vi.spyOn(ContactAPI, 'list').mockResolvedValue(answer([]));
      await visit('/leads');

      expect(wrapper.text()).toContain('No leads yet');
    });
  });

  it('sends the old "Active" address to the online filter', async () => {
    const { redirect } = contactRoutes[0].children.find(
      ({ path }) => path === 'active'
    );
    expect(redirect({ params: { accountId: '3' } })).toEqual({
      name: 'contacts_dashboard_index',
      params: { accountId: '3' },
      query: { situation: 'online' },
    });
  });
});
