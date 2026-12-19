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
import FollowupsListPage from './FollowupsListPage.vue';

const push = vi.fn();

vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));

vi.mock('dashboard/api/crmFollowups', () => ({
  default: {
    get: vi.fn(),
    update: vi.fn(),
    delete: vi.fn(),
    duplicate: vi.fn(),
  },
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

vi.mock('../components/TemplatesDialog.vue', async () => {
  const vue = await import('vue');
  return {
    default: vue.defineComponent({
      name: 'TemplatesDialog',
      emits: ['created'],
      setup(_props, { expose }) {
        const isOpen = vue.ref(false);
        expose({
          open: () => {
            isOpen.value = true;
          },
        });
        return () =>
          isOpen.value ? vue.h('div', { 'data-test': 'templates' }) : null;
      },
    }),
  };
});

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

const buildFlow = (attributes = {}) => ({
  id: 7,
  name: 'Orçamento sem resposta',
  description: 'Cobra o cliente depois do orçamento',
  trigger_type: 'silence',
  active: false,
  active_runs_count: 0,
  updated_at: '2026-12-15T12:00:00Z',
  ...attributes,
});

const FLOWS = [
  buildFlow(),
  buildFlow({
    id: 8,
    name: 'Boas-vindas',
    description: '',
    trigger_type: 'lead_received',
    active: true,
    active_runs_count: 3,
  }),
];

const mountPage = () =>
  mount(FollowupsListPage, {
    global: { stubs: { RouterLink: RouterLinkStub, Dialog: DialogStub } },
  });

const rows = wrapper => wrapper.findAll('[data-test="flow-row"]');

describe('FollowupsListPage', () => {
  afterEach(() => vi.clearAllMocks());

  it('lists the flows with trigger, state, runs in progress and link', async () => {
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: FLOWS } });
    const wrapper = mountPage();
    await flushPromises();

    expect(rows(wrapper)).toHaveLength(2);
    expect(rows(wrapper)[0].text()).toContain('Orçamento sem resposta');
    expect(rows(wrapper)[0].text()).toContain('CRM_FOLLOWUPS.TRIGGERS.silence');
    expect(rows(wrapper)[0].text()).toContain('CRM_FOLLOWUPS.OFF');
    expect(rows(wrapper)[1].text()).toContain('CRM_FOLLOWUPS.ON');
    expect(
      rows(wrapper)[1].find('[data-test="active-runs"]').classes()
    ).toContain('text-n-amber-11');
    expect(
      rows(wrapper)[0].find('[data-test="active-runs"]').classes()
    ).not.toContain('text-n-amber-11');
    expect(rows(wrapper)[0].findComponent(RouterLinkStub).props('to')).toEqual({
      name: ROUTES.BUILDER,
      params: { accountId: 1, flowId: 7 },
    });
  });

  it('says when there are no flows and opens the new flow screen', async () => {
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="empty"]').exists()).toBe(true);
    await wrapper.find('[data-test="create-flow"]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: ROUTES.NEW,
      params: { accountId: 1 },
    });
  });

  it('offers to try again when loading fails', async () => {
    CrmFollowupsAPI.get.mockRejectedValueOnce(new Error('offline'));
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'CRM_FOLLOWUPS.LIST.LOAD_ERROR'
    );
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: FLOWS } });
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'CRM_FOLLOWUPS.RETRY')
      .trigger('click');
    await flushPromises();

    expect(rows(wrapper)).toHaveLength(2);
  });

  it('turns a flow on only after confirming that it sends messages', async () => {
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: FLOWS } });
    CrmFollowupsAPI.update.mockResolvedValue({
      data: buildFlow({ active: true }),
    });
    const wrapper = mountPage();
    await flushPromises();

    await rows(wrapper)[0].find('[data-test="flow-toggle"]').trigger('click');
    expect(CrmFollowupsAPI.update).not.toHaveBeenCalled();
    expect(wrapper.find('[data-test="dialog-title"]').text()).toBe(
      'CRM_FOLLOWUPS.CONFIRM.ACTIVATE.TITLE'
    );

    await wrapper.find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.update).toHaveBeenCalledWith(7, { active: true });
    expect(useAlert).toHaveBeenCalledWith('CRM_FOLLOWUPS.ACTIVATED');
    expect(rows(wrapper)[0].text()).toContain('CRM_FOLLOWUPS.ON');
  });

  it('turns a flow off after warning that runs are cancelled', async () => {
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: FLOWS } });
    CrmFollowupsAPI.update.mockResolvedValue({
      data: { ...FLOWS[1], active: false, active_runs_count: 0 },
    });
    const wrapper = mountPage();
    await flushPromises();

    await rows(wrapper)[1].find('[data-test="flow-toggle"]').trigger('click');
    expect(wrapper.find('[data-test="dialog-title"]').text()).toBe(
      'CRM_FOLLOWUPS.CONFIRM.DEACTIVATE.TITLE'
    );
    await wrapper.find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.update).toHaveBeenCalledWith(8, { active: false });
    expect(rows(wrapper)[1].text()).toContain('CRM_FOLLOWUPS.OFF');
  });

  it('shows the server message when turning on fails', async () => {
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: FLOWS } });
    CrmFollowupsAPI.update.mockRejectedValue({
      response: { data: { message: 'Preencha a mensagem do passo' } },
    });
    const wrapper = mountPage();
    await flushPromises();

    await rows(wrapper)[0].find('[data-test="flow-toggle"]').trigger('click');
    await wrapper.find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('Preencha a mensagem do passo');
    expect(rows(wrapper)[0].text()).toContain('CRM_FOLLOWUPS.OFF');
  });

  it('duplicates a flow and opens the copy', async () => {
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: FLOWS } });
    CrmFollowupsAPI.duplicate.mockResolvedValue({
      data: buildFlow({ id: 9 }),
    });
    const wrapper = mountPage();
    await flushPromises();

    await rows(wrapper)[0]
      .find('[data-test="flow-duplicate"]')
      .trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.duplicate).toHaveBeenCalledWith(7);
    expect(push).toHaveBeenCalledWith({
      name: ROUTES.BUILDER,
      params: { accountId: 1, flowId: 9 },
    });
  });

  it('opens the templates and then the flow created from one', async () => {
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: FLOWS } });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="open-templates"]').trigger('click');
    expect(wrapper.find('[data-test="templates"]').exists()).toBe(true);
    wrapper
      .findComponent({ name: 'TemplatesDialog' })
      .vm.$emit('created', buildFlow({ id: 12 }));

    expect(push).toHaveBeenCalledWith({
      name: ROUTES.BUILDER,
      params: { accountId: 1, flowId: 12 },
    });
  });

  it('deletes a flow after confirming', async () => {
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: FLOWS } });
    CrmFollowupsAPI.delete.mockResolvedValue({});
    const wrapper = mountPage();
    await flushPromises();

    await rows(wrapper)[1].find('[data-test="flow-delete"]').trigger('click');
    expect(CrmFollowupsAPI.delete).not.toHaveBeenCalled();
    await wrapper.find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.delete).toHaveBeenCalledWith(8);
    expect(rows(wrapper)).toHaveLength(1);
    expect(useAlert).toHaveBeenCalledWith('CRM_FOLLOWUPS.DELETED');
  });

  it('explains that the "open a case" step now creates an alert, listing those flows', async () => {
    CrmFollowupsAPI.get.mockResolvedValue({
      data: { payload: [FLOWS[0], { ...FLOWS[1], legacy_case_step: true }] },
    });
    const wrapper = mountPage();
    await flushPromises();

    const notice = wrapper.find('[data-test="legacy-case-notice"]');
    expect(notice.text()).toContain('CRM_FOLLOWUPS.LIST.LEGACY_CASE.TITLE');
    expect(notice.text()).toContain(
      'CRM_FOLLOWUPS.LIST.LEGACY_CASE.DESCRIPTION'
    );
    const links = notice.findAll('[data-test="legacy-case-flow"]');
    expect(links.map(link => link.text())).toEqual(['Boas-vindas']);
    expect(rows(wrapper)).toHaveLength(2);
  });

  it('shows no notice when no flow has the old step', async () => {
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: FLOWS } });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="legacy-case-notice"]').exists()).toBe(
      false
    );
  });
});
