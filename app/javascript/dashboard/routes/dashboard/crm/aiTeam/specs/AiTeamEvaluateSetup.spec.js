import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { reactive } from 'vue';
import { withFullI18n } from 'test-i18n';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import AiTeamEvaluateSetup from '../components/AiTeamEvaluateSetup.vue';

withFullI18n('pt_BR');
// The route is shared: an old card left mounted would react to it.
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ dialog: [] }));
const route = reactive({ name: 'activity_log_ratings', query: {} });
const router = { replace: vi.fn(), push: vi.fn() };
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => route,
  useRouter: () => router,
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, query }),
  }),
}));
vi.mock('dashboard/api/crmAiAudit', () => ({
  default: { show: vi.fn(), update: vi.fn() },
}));
// The real dialog uses <dialog>.showModal(): the stub keeps its slot and its
// buttons, and says when it opens and closes.
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: [
      'title',
      'description',
      'showConfirmButton',
      'confirmButtonLabel',
      'cancelButtonLabel',
      'disableConfirmButton',
    ],
    emits: ['confirm', 'close'],
    data: () => ({ isOpen: false }),
    methods: {
      open() {
        this.isOpen = true;
        mocks.dialog.push('open');
      },
      close() {
        this.isOpen = false;
        mocks.dialog.push('close');
        this.$emit('close');
      },
    },
    // Like the real one, a form: sending it is the Salvar.
    template: `<form v-if="isOpen" data-testid="dialog" @submit.prevent="$emit('confirm')"><h2>{{ title }}</h2><p>{{ description }}</p><slot /><slot name="footer"><button type="button" data-testid="dialog-cancel" @click="close">{{ cancelButtonLabel }}</button><button v-if="showConfirmButton !== false" type="button" data-testid="dialog-save" :disabled="disableConfirmButton" @click="$emit('confirm')">{{ confirmButtonLabel }}</button></slot></form>`,
  },
}));
// The criteria and the schedule save on their own (their own specs).
vi.mock('../../aiAgents/components/AiAuditCriteria.vue', () => ({
  default: {
    props: ['criteria'],
    template:
      '<div data-testid="criteria"><form data-testid="criterion-form" @submit.prevent><input data-testid="criterion-name" /></form></div>',
  },
}));
// What it tells the dialog, like the real one: changed, valid and what to send.
vi.mock('../../aiAgents/components/AiAuditSettings.vue', () => ({
  default: {
    props: ['data', 'showEstimate', 'embedded'],
    data: () => ({ limit: '' }),
    computed: {
      isDirty() {
        return this.limit !== '';
      },
      isValid() {
        return this.limit !== 'x';
      },
    },
    methods: {
      params() {
        return { daily_limit: this.limit };
      },
    },
    template:
      '<div data-testid="setup-settings" :data-estimate="String(showEstimate)"><input v-model="limit" data-testid="setup-limit" /></div>',
  },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/crmAiTeam', () => ({
  AiTeamAgentsAPI: { get: vi.fn(), update: vi.fn() },
}));

const RULES = { auditor: ['scores_only', 'admins_only'] };

const agent = (kind, extra = {}) => ({
  kind,
  rules: RULES[kind] || [],
  enabled: true,
  autonomy: 'suggest',
  daily_limit: null,
  monthly_limit: null,
  business_hours_only: true,
  available: false,
  acts: true,
  permission: 'contact_edit',
  allowed: true,
  instructions: false,
  custom_instructions: '',
  max_instructions: 2000,
  ...extra,
});

const auditor = (extra = {}) =>
  agent('auditor', {
    available: true,
    acts: false,
    chat: false,
    enabled: false,
    instructions: true,
    permission: 'administrator',
    ...extra,
  });

const shows = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`).exists();
const withAgents = list =>
  AiTeamAgentsAPI.get.mockResolvedValue({
    data: { ai_ready: true, payload: list },
  });
const setup = (criteria = [{ id: 1, active: true }]) => ({
  data: { setting: { enabled: false }, criteria },
});
const mountCard = async () => {
  const wrapper = mount(AiTeamEvaluateSetup, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};
const card = wrapper => wrapper.get('[data-testid="evaluate-setup"]');
const saveButton = wrapper => wrapper.get('[data-testid="dialog-save"]');
const openByAddress = async (list = [auditor()]) => {
  withAgents(list);
  route.query = { configurar: 'auditor' };
  const wrapper = await mountCard();
  return { wrapper, dialog: wrapper.get('[data-testid="dialog"]') };
};

describe('AiTeamEvaluateSetup', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.dialog = [];
    route.query = {};
    CrmAiAuditAPI.show.mockResolvedValue(setup());
  });

  it('shows whether it rates and opens the setup through the address', async () => {
    withAgents([auditor()]);
    const wrapper = await mountCard();
    expect(card(wrapper).text()).toContain('Desligada');
    expect(
      card(wrapper).get('[role="switch"]').attributes('aria-checked')
    ).toBe('false');
    await wrapper.get('[data-testid="evaluate-setup-open"]').trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { configurar: 'auditor' },
    });
    expect(CrmAiAuditAPI.show).not.toHaveBeenCalled();
  });

  it('switches the audit on at once', async () => {
    withAgents([auditor()]);
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: auditor({ enabled: true }),
    });
    const wrapper = await mountCard();
    await card(wrapper).get('[role="switch"]').trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('auditor', {
      enabled: true,
    });
    expect(card(wrapper).text()).toContain('Ligada');
  });

  it('shows nothing to who may not change the Auditor', async () => {
    withAgents([auditor({ allowed: false })]);
    route.query = { configurar: 'auditor' };
    const wrapper = await mountCard();
    expect(shows(wrapper, 'evaluate-setup')).toBe(false);
    expect(mocks.dialog).toEqual([]);
    expect(CrmAiAuditAPI.show).not.toHaveBeenCalled();
  });

  it('has the switch, the criteria, the schedule and the instructions', async () => {
    const { wrapper, dialog } = await openByAddress();
    expect(mocks.dialog).toEqual(['open']);
    expect(dialog.text()).toContain('Configurar avaliação');
    const box = dialog.get('[data-testid="ai-team-auditor-setup"]');
    expect(box.find('[data-testid="criteria"]').exists()).toBe(true);
    expect(box.find('[data-testid="setup-settings"]').exists()).toBe(true);
    expect(box.find('textarea').exists()).toBe(true);
    expect(box.get('[data-testid="ai-team-evaluate-off"]').text()).toContain(
      'Avaliar está desligado'
    );
    expect(wrapper.getComponent(RouterLinkStub).props('to')).toEqual({
      name: 'crm_ai_knowledge',
      query: { configurar: 'curator' },
    });
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();

    await wrapper.get('[data-testid="dialog-cancel"]').trigger('click');
    await flushPromises();
    expect(router.replace).toHaveBeenCalledWith({
      query: { configurar: undefined },
    });
  });

  it('saves the switch, the instructions and the schedule on Salvar', async () => {
    const { wrapper, dialog } = await openByAddress([
      auditor({ custom_instructions: '[TESTE] Antes' }),
    ]);
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: auditor({ enabled: true }),
    });
    CrmAiAuditAPI.update.mockResolvedValue(setup());
    await dialog
      .get('[data-testid="evaluate-setup-dialog-switch"]')
      .trigger('click');
    await dialog.get('textarea').setValue('  [TESTE] Cite o protocolo  ');
    await dialog.get('[data-testid="setup-limit"]').setValue('20');
    expect(AiTeamAgentsAPI.update).not.toHaveBeenCalled();

    await saveButton(wrapper).trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('auditor', {
      enabled: true,
      custom_instructions: '[TESTE] Cite o protocolo',
    });
    expect(CrmAiAuditAPI.update).toHaveBeenCalledWith({ daily_limit: '20' });
    expect(mocks.dialog).toEqual(['open', 'close']);
  });

  it('does not save a schedule that is not valid', async () => {
    const { wrapper, dialog } = await openByAddress();
    await dialog.get('[data-testid="setup-limit"]').setValue('x');
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('asks for an active criterion before turning it on', async () => {
    CrmAiAuditAPI.show.mockResolvedValue(setup([]));
    const { wrapper, dialog } = await openByAddress();
    await dialog
      .get('[data-testid="evaluate-setup-dialog-switch"]')
      .trigger('click');
    expect(shows(wrapper, 'ai-team-evaluate-needs-criteria')).toBe(true);
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('does not send the instructions from the Critérios e horário', async () => {
    withAgents([auditor({ custom_instructions: '[TESTE] instrução' })]);
    route.query = { configurar: 'auditor' };
    const wrapper = await mountCard();
    const dialog = wrapper.get('[data-testid="dialog"]');
    await dialog.get('textarea').setValue('[TESTE] instrução x');
    expect(saveButton(wrapper).attributes('disabled')).toBeUndefined();

    const enter = selector => {
      const event = new KeyboardEvent('keydown', {
        key: 'Enter',
        bubbles: true,
        cancelable: true,
      });
      dialog.get(selector).element.dispatchEvent(event);
      return event.defaultPrevented;
    };
    // Enter in a field of the schedule does not send the dialog form.
    expect(enter('[data-testid="setup-limit"]')).toBe(true);
    // A criterion being written keeps its Enter, and its submit stays there.
    expect(enter('[data-testid="criterion-name"]')).toBe(false);
    expect(enter('textarea')).toBe(false);
    await dialog.get('[data-testid="criterion-form"]').trigger('submit');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).not.toHaveBeenCalled();
    expect(mocks.dialog).toEqual(['open']);

    // The Salvar of the footer still saves the instructions.
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: auditor({ custom_instructions: '[TESTE] instrução x' }),
    });
    await dialog.trigger('submit');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('auditor', {
      custom_instructions: '[TESTE] instrução x',
    });
  });
});
