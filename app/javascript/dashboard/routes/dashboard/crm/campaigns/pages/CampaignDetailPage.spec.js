import { defineComponent, h, reactive, ref } from 'vue';
import { createI18n } from 'vue-i18n';
import {
  config,
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import CrmCampaignsAPI from 'dashboard/api/crmCampaigns';
import { useAlert } from 'dashboard/composables';
import crmCampaigns from 'dashboard/i18n/locale/en/crmCampaigns.json';
import { ROUTES } from '../helpers/constants';
import CampaignDetailPage from './CampaignDetailPage.vue';

const push = vi.fn();
const route = reactive({ params: { campaignId: '42' } });

vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({ push }),
}));

vi.mock('dashboard/api/crmCampaigns', () => ({
  default: {
    show: vi.fn(),
    preview: vi.fn(),
    start: vi.fn(),
    cancel: vi.fn(),
    delete: vi.fn(),
  },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<header><h1>{{ title }}</h1><slot name="actions" /></header>',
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

// Real English copy of the campaigns, so the start dialog shows the count.
config.global.plugins = [
  createI18n({ legacy: false, locale: 'en', messages: { en: crmCampaigns } }),
];

// The real dialog relies on <dialog>.showModal, missing in jsdom. The stub
// keeps the description, the disabled confirm and the default slot.
const DialogStub = defineComponent({
  props: {
    title: { type: String, default: '' },
    description: { type: String, default: '' },
    confirmButtonLabel: { type: String, default: '' },
    disableConfirmButton: { type: Boolean, default: false },
  },
  emits: ['confirm'],
  setup(props, { emit, expose, slots }) {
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
            h('p', { 'data-test': 'dialog-description' }, props.description),
            slots.default?.(),
            h(
              'button',
              {
                'data-test': 'dialog-confirm',
                disabled: props.disableConfirmButton,
                onClick: () => emit('confirm'),
              },
              props.confirmButtonLabel
            ),
          ])
        : null;
  },
});

const AUDIENCE = { funnel_id: 1, stage_ids: [11], inbox_ids: [], label: null };

const buildCampaign = (attributes = {}) => ({
  id: 42,
  name: 'Convite para o evento',
  kind: 'message',
  status: 'draft',
  content: 'Oi {{contact.first_name}}!',
  followup_flow: null,
  audience: AUDIENCE,
  audience_names: {
    funnel: { id: 1, name: 'Vendas' },
    stages: [{ id: 11, name: 'Novo' }],
    inboxes: [],
    label: null,
  },
  recipients_count: 0,
  counts: {},
  editable: true,
  cancellable: false,
  deletable: true,
  created_by: { id: 1, name: 'Ana Admin' },
  started_by: null,
  created_at: '2026-12-17T12:00:00Z',
  started_at: null,
  finished_at: null,
  recipients: [],
  ...attributes,
});

const RUNNING = {
  status: 'running',
  editable: false,
  cancellable: true,
  deletable: false,
  recipients_count: 3,
  counts: { pending: 1, queued: 0, sent: 1, skipped: 0, failed: 1 },
  started_at: '2026-12-17T12:05:00Z',
  started_by: { id: 1, name: 'Ana Admin' },
  recipients: [
    {
      id: 1,
      status: 'failed',
      error_code: 'messaging_window_closed',
      card: { id: 9, title: 'Orçamento cozinha' },
      contact: { id: 5, name: 'Maria Teste' },
      conversation: { id: 77, display_id: 12 },
      inbox: { id: 3, name: 'WhatsApp Loja' },
      followup_run: null,
      updated_at: '2026-12-17T12:06:00Z',
    },
    {
      id: 2,
      status: 'skipped',
      error_code: 'some_unknown_code',
      card: { id: 10, title: 'Orçamento sala' },
      contact: { id: 6, name: 'João Teste' },
      conversation: null,
      inbox: null,
      followup_run: null,
      updated_at: '2026-12-17T12:06:00Z',
    },
  ],
};

const PREVIEW = {
  count: 37,
  max_recipients: 1000,
  over_limit: false,
  opted_out_count: 2,
  account_paused: false,
  sample: [],
};

const mountPage = () =>
  mount(CampaignDetailPage, {
    global: { stubs: { Dialog: DialogStub, RouterLink: RouterLinkStub } },
  });

const dialog = wrapper => wrapper.find('[data-test="dialog"]');

describe('CampaignDetailPage', () => {
  beforeEach(() => {
    route.params = { campaignId: '42' };
  });

  afterEach(() => {
    vi.clearAllMocks();
    vi.useRealTimers();
  });

  it('shows the draft summary with start, edit and delete', async () => {
    CrmCampaignsAPI.show.mockResolvedValue({ data: buildCampaign() });
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmCampaignsAPI.show).toHaveBeenCalledWith('42');
    expect(wrapper.find('[data-test="content"]').text()).toBe(
      'Oi {{contact.first_name}}!'
    );
    expect(wrapper.find('[data-test="summary"]').text()).toContain('Vendas');
    expect(wrapper.find('[data-test="start"]').exists()).toBe(true);
    expect(wrapper.find('[data-test="edit"]').exists()).toBe(true);
    expect(wrapper.find('[data-test="delete"]').exists()).toBe(true);
    expect(wrapper.find('[data-test="cancel"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="counters"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="no-recipients"]').exists()).toBe(true);
  });

  it('shows the audience count before starting and starts only on confirm', async () => {
    CrmCampaignsAPI.show.mockResolvedValue({ data: buildCampaign() });
    CrmCampaignsAPI.preview.mockResolvedValue({ data: PREVIEW });
    CrmCampaignsAPI.start.mockResolvedValue({
      data: buildCampaign(RUNNING),
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="start"]').trigger('click');
    await flushPromises();

    expect(CrmCampaignsAPI.preview).toHaveBeenCalledWith(AUDIENCE);
    expect(CrmCampaignsAPI.start).not.toHaveBeenCalled();
    expect(
      dialog(wrapper).find('[data-test="dialog-description"]').text()
    ).toBe(
      'The message will be queued for 37 contacts now. This can not be undone, only cancelled while it is still in the queue.'
    );
    expect(dialog(wrapper).find('[data-test="start-opted-out"]').exists()).toBe(
      true
    );
    const confirm = dialog(wrapper).find('[data-test="dialog-confirm"]');
    expect(confirm.attributes('disabled')).toBeUndefined();

    await confirm.trigger('click');
    await flushPromises();

    expect(CrmCampaignsAPI.start).toHaveBeenCalledWith(42);
    expect(dialog(wrapper).exists()).toBe(false);
    expect(useAlert).toHaveBeenCalled();
    expect(wrapper.find('[data-test="status"]').classes()).toContain(
      'text-n-amber-11'
    );
    expect(wrapper.find('[data-test="start"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="cancel"]').exists()).toBe(true);
  });

  it('sends a single start request on a double click', async () => {
    CrmCampaignsAPI.show.mockResolvedValue({ data: buildCampaign() });
    CrmCampaignsAPI.preview.mockResolvedValue({ data: PREVIEW });
    let resolveStart;
    CrmCampaignsAPI.start.mockReturnValue(
      new Promise(resolve => {
        resolveStart = resolve;
      })
    );
    const wrapper = mountPage();
    await flushPromises();
    await wrapper.find('[data-test="start"]').trigger('click');
    await flushPromises();

    const confirm = dialog(wrapper).find('[data-test="dialog-confirm"]');
    await confirm.trigger('click');
    await confirm.trigger('click');
    resolveStart({ data: buildCampaign(RUNNING) });
    await flushPromises();

    expect(CrmCampaignsAPI.start).toHaveBeenCalledTimes(1);
  });

  it('describes the follow-up start for a flow campaign', async () => {
    CrmCampaignsAPI.show.mockResolvedValue({
      data: buildCampaign({
        kind: 'flow',
        content: null,
        followup_flow: { id: 7, name: 'Orçamento sem resposta', active: true },
      }),
    });
    let resolvePreview;
    CrmCampaignsAPI.preview.mockReturnValue(
      new Promise(resolve => {
        resolvePreview = resolve;
      })
    );
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="summary"]').text()).toContain(
      'Orçamento sem resposta'
    );
    await wrapper.find('[data-test="start"]').trigger('click');
    expect(
      dialog(wrapper).find('[data-test="dialog-description"]').text()
    ).toBe('Counting the audience...');
    expect(
      dialog(wrapper)
        .find('[data-test="dialog-confirm"]')
        .attributes('disabled')
    ).toBeDefined();

    resolvePreview({ data: PREVIEW });
    await flushPromises();

    expect(
      dialog(wrapper).find('[data-test="dialog-description"]').text()
    ).toBe(
      'The follow-up will start for 37 contacts now. Each one can still be cancelled later.'
    );
  });

  it.each([
    ['over the limit', { count: 1200, over_limit: true }, 'start-over-limit'],
    ['paused', { account_paused: true }, 'start-paused'],
    ['empty', { count: 0, opted_out_count: 0 }, null],
  ])('blocks start when the audience is %s', async (_name, preview, marker) => {
    CrmCampaignsAPI.show.mockResolvedValue({ data: buildCampaign() });
    CrmCampaignsAPI.preview.mockResolvedValue({
      data: { ...PREVIEW, ...preview },
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="start"]').trigger('click');
    await flushPromises();

    const confirm = dialog(wrapper).find('[data-test="dialog-confirm"]');
    expect(confirm.attributes('disabled')).toBeDefined();
    if (marker) {
      expect(dialog(wrapper).find(`[data-test="${marker}"]`).exists()).toBe(
        true
      );
    }
    await confirm.trigger('click');
    expect(CrmCampaignsAPI.start).not.toHaveBeenCalled();
  });

  it('closes the start dialog and alerts when the count fails', async () => {
    CrmCampaignsAPI.show.mockResolvedValue({ data: buildCampaign() });
    CrmCampaignsAPI.preview.mockRejectedValue({
      response: { data: { message: 'Funil não encontrado' } },
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="start"]').trigger('click');
    await flushPromises();

    expect(dialog(wrapper).exists()).toBe(false);
    expect(useAlert).toHaveBeenCalledWith('Funil não encontrado');
  });

  it('shows the counters and the recipients of a running campaign', async () => {
    CrmCampaignsAPI.show.mockResolvedValue({ data: buildCampaign(RUNNING) });
    const wrapper = mountPage();
    await flushPromises();

    const counter = status =>
      wrapper.find(`[data-test="counters"] [data-status="${status}"] span`);
    expect(counter('failed').text()).toBe('1');
    expect(counter('failed').classes()).toContain('text-n-ruby-11');
    expect(counter('pending').classes()).toContain('text-n-amber-11');
    expect(counter('sent').classes()).toContain('text-n-slate-12');
    expect(
      wrapper.find('[data-test="counters"] [data-status="enrolled"]').exists()
    ).toBe(false);

    const rows = wrapper.findAll('[data-test="recipient-row"]');
    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('Maria Teste');
    expect(rows[0].find('[data-test="recipient-status"]').classes()).toContain(
      'text-n-ruby-11'
    );
    expect(rows[0].find('[data-test="recipient-error"]').text()).toBe(
      'The messaging window of the channel was closed'
    );
    expect(rows[0].findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'inbox_conversation',
      params: { accountId: 1, conversation_id: 12 },
    });
    expect(rows[1].find('[data-test="recipient-error"]').text()).toBe(
      'Reason: some_unknown_code'
    );
  });

  it('cancels a running campaign only after the confirmation', async () => {
    CrmCampaignsAPI.show.mockResolvedValue({ data: buildCampaign(RUNNING) });
    CrmCampaignsAPI.cancel.mockResolvedValue({
      data: buildCampaign({
        ...RUNNING,
        status: 'cancelled',
        cancellable: false,
        deletable: true,
      }),
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="cancel"]').trigger('click');
    expect(CrmCampaignsAPI.cancel).not.toHaveBeenCalled();

    await dialog(wrapper).find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmCampaignsAPI.cancel).toHaveBeenCalledWith(42);
    expect(wrapper.find('[data-test="cancel"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="delete"]').exists()).toBe(true);
  });

  it('deletes and goes back to the list', async () => {
    CrmCampaignsAPI.show.mockResolvedValue({ data: buildCampaign() });
    CrmCampaignsAPI.delete.mockResolvedValue({});
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="delete"]').trigger('click');
    await dialog(wrapper).find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmCampaignsAPI.delete).toHaveBeenCalledWith(42);
    expect(push).toHaveBeenCalledWith({
      name: ROUTES.INDEX,
      params: { accountId: 1 },
    });
  });

  it('refreshes itself while the campaign can still be cancelled', async () => {
    vi.useFakeTimers();
    CrmCampaignsAPI.show
      .mockResolvedValueOnce({ data: buildCampaign(RUNNING) })
      .mockResolvedValueOnce({
        data: buildCampaign({
          ...RUNNING,
          status: 'finished',
          cancellable: false,
          deletable: true,
        }),
      });
    const wrapper = mountPage();
    await flushPromises();
    expect(CrmCampaignsAPI.show).toHaveBeenCalledTimes(1);

    await vi.advanceTimersByTimeAsync(10000);
    await flushPromises();
    expect(CrmCampaignsAPI.show).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-test="cancel"]').exists()).toBe(false);

    await vi.advanceTimersByTimeAsync(30000);
    expect(CrmCampaignsAPI.show).toHaveBeenCalledTimes(2);
  });
});
