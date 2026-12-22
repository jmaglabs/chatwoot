import { defineComponent, h, ref } from 'vue';
import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import { useAlert } from 'dashboard/composables';
import { ROUTES } from '../helpers/constants';
import FollowupQueuePage from './FollowupQueuePage.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

const push = vi.fn();
const isAdmin = ref(true);

vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));

vi.mock('dashboard/api/crmFollowups', () => ({
  default: { getQueue: vi.fn(), changeQueueRun: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin }),
}));

vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    template: '<header><slot name="tabs" /><slot name="actions" /></header>',
  },
}));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}) => ({ name, params }),
  }),
}));

enableAutoUnmount(afterEach);

// The real dialog relies on <dialog>.showModal, missing in jsdom.
const DialogStub = defineComponent({
  emits: ['confirm'],
  setup(_, { emit, expose }) {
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
        ? h('button', {
            'data-test': 'dialog-confirm',
            onClick: () => emit('confirm'),
          })
        : null;
  },
});

const buildRun = (attributes = {}) => ({
  id: 90,
  flow_id: 7,
  flow_name: 'Orçamento sem resposta',
  status: 'waiting',
  current_step_type: 'wait',
  paused_at: null,
  next_step: {
    type: 'send_message',
    at: '2099-12-17T12:00:00Z',
    awaiting_reply: false,
    preview: 'Oi Ana, tudo bem?',
    window_closed: true,
  },
  conversation: {
    id: 1,
    display_id: 31,
    contact_name: 'Ana Ribeiro',
    inbox_name: 'WhatsApp',
  },
  ...attributes,
});

const respondWith = (runs, meta = {}) => ({
  data: {
    payload: runs,
    flows: runs.length ? [{ id: 7, name: 'Orçamento sem resposta' }] : [],
    meta: { count: runs.length, current_page: 1, per_page: 25, ...meta },
  },
});

const mountPage = async () => {
  const wrapper = mount(FollowupQueuePage, {
    global: { stubs: { RouterLink: RouterLinkStub, Dialog: DialogStub } },
  });
  await flushPromises();
  return wrapper;
};

const rows = wrapper => wrapper.findAll('[data-test="queue-run"]');

describe('FollowupQueuePage', () => {
  beforeEach(() => {
    isAdmin.value = true;
    CrmFollowupsAPI.getQueue.mockResolvedValue(respondWith([buildRun()]));
    CrmFollowupsAPI.changeQueueRun.mockResolvedValue({ data: {} });
  });

  afterEach(() => {
    vi.useRealTimers();
    vi.clearAllMocks();
  });

  it('lets a role that only reads pause and cancel, not resume', async () => {
    denied.add('conversation_reply');
    CrmFollowupsAPI.getQueue.mockResolvedValue(
      respondWith([
        buildRun(),
        buildRun({ id: 91, paused_at: '2026-12-17T12:00:00Z' }),
      ])
    );
    const [running, paused] = rows(await mountPage());

    expect(running.find('[data-test="pause-run"]').exists()).toBe(true);
    expect(paused.find('[data-test="resume-run"]').exists()).toBe(false);
    expect(paused.find('[data-test="pause-run"]').exists()).toBe(false);
    expect(paused.find('[data-test="cancel-run"]').exists()).toBe(true);
  });

  it('lists contact, flow, current step, what comes next and situation', async () => {
    const wrapper = await mountPage();

    expect(CrmFollowupsAPI.getQueue).toHaveBeenCalledWith({ page: 1 });
    const row = rows(wrapper)[0];
    expect(row.text()).toContain('Ana Ribeiro');
    expect(row.text()).toContain('Orçamento sem resposta');
    expect(row.text()).toContain('WhatsApp');
    expect(row.text()).toContain('CRM_FOLLOWUPS.PANEL.CURRENT_STEP');
    expect(row.text()).toContain('Oi Ana, tudo bem?');
    expect(row.find('[data-test="next-step-window"]').exists()).toBe(true);
    expect(row.find('[data-test="situation"]').text()).toBe(
      'CRM_FOLLOWUPS.SITUATIONS.scheduled'
    );
    expect(row.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'inbox_conversation',
      params: { conversation_id: 31 },
    });
    expect(wrapper.find('[data-test="pagination"]').exists()).toBe(false);
  });

  it('shows the tabs to administrators only', async () => {
    let wrapper = await mountPage();
    await wrapper
      .findAll('[data-test="followup-tabs"] button')[0]
      .trigger('click');
    expect(push).toHaveBeenCalledWith({ name: ROUTES.INDEX, params: {} });

    isAdmin.value = false;
    wrapper = await mountPage();
    expect(wrapper.find('[data-test="followup-tabs"]').exists()).toBe(false);
  });

  it('filters by contact, flow and situation from the first page', async () => {
    const wrapper = await mountPage();
    vi.useFakeTimers();
    CrmFollowupsAPI.getQueue.mockResolvedValue(respondWith([]));

    await wrapper.find('[data-test="flow-filter"] select').setValue(7);
    await wrapper
      .find('[data-test="situation-filter"] select')
      .setValue('paused');
    await wrapper.find('[data-test="search"] input').setValue(' ana ');
    await vi.advanceTimersByTimeAsync(500);

    expect(CrmFollowupsAPI.getQueue).toHaveBeenLastCalledWith({
      page: 1,
      q: 'ana',
      flow_id: 7,
      situation: 'paused',
    });
    expect(wrapper.find('[data-test="empty"]').text()).toContain(
      'CRM_FOLLOWUPS.QUEUE.NO_RESULTS'
    );
    // The chosen flow stays in the filter even with nothing in progress.
    expect(wrapper.find('[data-test="flow-filter"] select').element.value).toBe(
      '7'
    );
  });

  it('changes the page', async () => {
    CrmFollowupsAPI.getQueue.mockResolvedValue(
      respondWith([buildRun()], { count: 60 })
    );
    const wrapper = await mountPage();
    wrapper
      .findComponent({ name: 'PaginationFooter' })
      .vm.$emit('update:currentPage', 2);

    expect(CrmFollowupsAPI.getQueue).toHaveBeenLastCalledWith({ page: 2 });
  });

  it('pauses and resumes right away, and reads the list again', async () => {
    const wrapper = await mountPage();
    CrmFollowupsAPI.getQueue.mockResolvedValue(
      respondWith([buildRun({ paused_at: '2026-12-18T10:00:00Z' })])
    );
    await wrapper.find('[data-test="pause-run"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.changeQueueRun).toHaveBeenCalledWith(90, 'pause');
    expect(useAlert).toHaveBeenCalledWith('CRM_FOLLOWUPS.RUN_ACTIONS.PAUSED');
    expect(wrapper.find('[data-test="situation"]').text()).toBe(
      'CRM_FOLLOWUPS.SITUATIONS.paused'
    );

    await wrapper.find('[data-test="resume-run"]').trigger('click');
    await flushPromises();
    expect(CrmFollowupsAPI.changeQueueRun).toHaveBeenLastCalledWith(
      90,
      'resume'
    );
  });

  it('cancels only after confirming', async () => {
    const wrapper = await mountPage();
    await wrapper.find('[data-test="cancel-run"]').trigger('click');
    expect(CrmFollowupsAPI.changeQueueRun).not.toHaveBeenCalled();

    CrmFollowupsAPI.getQueue.mockResolvedValue(respondWith([]));
    await wrapper.find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.changeQueueRun).toHaveBeenCalledWith(90, 'cancel');
    expect(wrapper.find('[data-test="empty"]').text()).toContain(
      'CRM_FOLLOWUPS.QUEUE.EMPTY'
    );
  });

  it('shows the server message and reads the list again after a refusal', async () => {
    CrmFollowupsAPI.changeQueueRun.mockRejectedValue({
      response: { data: { message: 'Este follow-up já terminou.' } },
    });
    const wrapper = await mountPage();
    CrmFollowupsAPI.getQueue.mockResolvedValue(respondWith([]));
    await wrapper.find('[data-test="pause-run"]').trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('Este follow-up já terminou.');
    expect(rows(wrapper)).toHaveLength(0);
  });

  it('offers to try again when loading fails', async () => {
    CrmFollowupsAPI.getQueue.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountPage();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'CRM_FOLLOWUPS.LIST.LOAD_ERROR'
    );
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'CRM_FOLLOWUPS.RETRY')
      .trigger('click');
    await flushPromises();
    expect(rows(wrapper)).toHaveLength(1);
  });
});
