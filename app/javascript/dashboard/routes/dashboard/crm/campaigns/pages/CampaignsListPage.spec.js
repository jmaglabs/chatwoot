import { defineComponent, h, ref } from 'vue';
import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import CrmCampaignsAPI from 'dashboard/api/crmCampaigns';
import { useAlert } from 'dashboard/composables';
import { ROUTES } from '../helpers/constants';
import CampaignsListPage from './CampaignsListPage.vue';

const push = vi.fn();

vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));

vi.mock('dashboard/api/crmCampaigns', () => ({
  default: { get: vi.fn(), delete: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="actions" /></header>',
  },
}));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: 1, ...params },
    }),
  }),
}));

enableAutoUnmount(afterEach);

// The real dialog relies on <dialog>.showModal, missing in jsdom.
const DialogStub = defineComponent({
  props: {
    title: { type: String, default: '' },
    confirmButtonLabel: { type: String, default: '' },
  },
  emits: ['confirm'],
  setup(props, { emit, expose }) {
    const isOpen = ref(false);
    expose({
      open: () => {
        isOpen.value = true;
      },
      close: () => {
        isOpen.value = false;
      },
    });
    return () =>
      isOpen.value
        ? h('div', { 'data-test': 'dialog' }, [
            h('p', { 'data-test': 'dialog-title' }, props.title),
            h(
              'button',
              { 'data-test': 'dialog-confirm', onClick: () => emit('confirm') },
              props.confirmButtonLabel
            ),
          ])
        : null;
  },
});

const buildCampaign = (attributes = {}) => ({
  id: 1,
  name: 'Reativar orçamentos parados',
  kind: 'message',
  status: 'draft',
  funnel_name: 'Vendas',
  recipients_count: 0,
  counts: {},
  editable: true,
  cancellable: false,
  deletable: true,
  created_at: '2026-12-17T12:00:00Z',
  ...attributes,
});

const mountPage = () =>
  mount(CampaignsListPage, {
    global: { stubs: { Dialog: DialogStub, RouterLink: RouterLinkStub } },
  });

describe('CampaignsListPage', () => {
  afterEach(() => vi.clearAllMocks());

  it('shows the empty state', async () => {
    CrmCampaignsAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="empty"]').exists()).toBe(true);
    expect(wrapper.findAll('[data-test="campaign-row"]')).toHaveLength(0);
  });

  it('shows an error with retry when the list fails', async () => {
    CrmCampaignsAPI.get.mockRejectedValueOnce(new Error('boom'));
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').exists()).toBe(true);

    CrmCampaignsAPI.get.mockResolvedValue({
      data: { payload: [buildCampaign()] },
    });
    await wrapper.find('[role="alert"] + button').trigger('click');
    await flushPromises();

    expect(wrapper.findAll('[data-test="campaign-row"]')).toHaveLength(1);
  });

  it('links each campaign to its detail and paints only failures red and waiting amber', async () => {
    CrmCampaignsAPI.get.mockResolvedValue({
      data: {
        payload: [
          buildCampaign(),
          buildCampaign({
            id: 2,
            name: 'Convite para o evento',
            status: 'running',
            recipients_count: 10,
            counts: { pending: 2, queued: 1, sent: 5, failed: 2 },
            cancellable: true,
            deletable: false,
          }),
        ],
      },
    });
    const wrapper = mountPage();
    await flushPromises();

    const rows = wrapper.findAll('[data-test="campaign-row"]');
    expect(rows).toHaveLength(2);
    expect(rows[1].text()).toContain('Convite para o evento');
    expect(rows[1].findComponent(RouterLinkStub).props('to')).toEqual({
      name: ROUTES.DETAIL,
      params: { accountId: 1, campaignId: 2 },
    });

    // A draft shows no progress.
    expect(rows[0].find('[data-test="campaign-waiting"]').exists()).toBe(false);
    expect(rows[0].find('[data-test="campaign-failed"]').exists()).toBe(false);

    const waiting = rows[1].find('[data-test="campaign-waiting"]');
    const failed = rows[1].find('[data-test="campaign-failed"]');
    expect(waiting.classes()).toContain('text-n-amber-11');
    expect(failed.classes()).toContain('text-n-ruby-11');
    expect(rows[1].find('[data-test="campaign-status"]').classes()).toContain(
      'text-n-amber-11'
    );

    // No coloured side stripe on the rows.
    rows.forEach(row => {
      expect(row.classes().some(name => /^border-l/.test(name))).toBe(false);
    });

    // Only deletable campaigns offer delete.
    expect(rows[0].find('[data-test="campaign-delete"]').exists()).toBe(true);
    expect(rows[1].find('[data-test="campaign-delete"]').exists()).toBe(false);
  });

  it('goes to the new campaign page', async () => {
    CrmCampaignsAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="create-campaign"]').trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: ROUTES.NEW,
      params: { accountId: 1 },
    });
  });

  it('deletes a campaign only after the confirmation', async () => {
    CrmCampaignsAPI.get.mockResolvedValue({
      data: { payload: [buildCampaign()] },
    });
    CrmCampaignsAPI.delete.mockResolvedValue({});
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="campaign-delete"]').trigger('click');
    expect(CrmCampaignsAPI.delete).not.toHaveBeenCalled();
    expect(wrapper.find('[data-test="dialog"]').exists()).toBe(true);

    await wrapper.find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmCampaignsAPI.delete).toHaveBeenCalledWith(1);
    expect(wrapper.findAll('[data-test="campaign-row"]')).toHaveLength(0);
    expect(wrapper.find('[data-test="dialog"]').exists()).toBe(false);
    expect(useAlert).toHaveBeenCalled();
  });
});
