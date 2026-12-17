import { shallowMount } from '@vue/test-utils';
import { computed, ref } from 'vue';
import ContactPanel from '../ContactPanel.vue';

const { state, updateUISettings } = vi.hoisted(() => ({
  state: { role: 'agent', uiSettings: {}, lookupEnabled: false },
  updateUISettings: vi.fn(),
}));

const INBOX = { id: 3, name: 'WhatsApp Vendas' };

vi.mock('dashboard/composables/store', () => {
  const getters = {
    getCurrentRole: () => state.role,
    getSelectedChat: () => ({
      id: 1,
      inbox_id: 3,
      meta: { sender: { id: 5 } },
    }),
    'conversationMetadata/getConversationMetadata': () => () => ({}),
    'contacts/getContact': () => id => ({ id, name: 'Maria Exemplo' }),
    getAppliedContactFilter: () => null,
    'inboxes/getInbox': () => id => (id === 3 ? INBOX : {}),
  };
  return {
    useMapGetter: key => computed(() => getters[key]()),
    useFunctionGetter: (_getter, id) =>
      computed(() => ({
        enabled: id === 'external_contact_lookup' ? state.lookupEnabled : false,
      })),
    useStore: () => ({ dispatch: vi.fn() }),
  };
});
vi.mock('dashboard/composables/useExternalContactLookup', async () => {
  const vue = await import('vue');
  return {
    useExternalContactLookup: () => ({
      status: vue.ref('found'),
      result: vue.ref(null),
      errorCode: vue.ref(''),
      systemName: vue.ref('CRM Exemplo'),
      isPending: vue.ref(false),
      refresh: vi.fn(),
      load: vi.fn(),
    }),
  };
});
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    isCloudFeatureEnabled: () => false,
    isModuleOn: () => true,
  }),
}));
vi.mock('dashboard/composables/useSessionVerification', () => ({
  useSessionVerification: () => ({ isUnverifiedSession: ref(false) }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    uiSettings: computed(() => state.uiSettings),
    updateUISettings,
    isContactSidebarItemOpen: () => false,
    conversationSidebarItemsOrder: ref([{ name: 'conversation_actions' }]),
    toggleSidebarUIState: vi.fn(),
    isOnExpandedLayout: ref(false),
  }),
}));

const AccordionStub = {
  name: 'AccordionItem',
  props: { title: String, isOpen: Boolean, fixed: Boolean },
  emits: ['toggle'],
  template:
    '<section :data-title="title" :data-open="String(isOpen)"><slot v-if="isOpen" /></section>',
};

const mountPanel = () =>
  shallowMount(ContactPanel, {
    props: { conversationId: 12, inboxId: 3 },
    global: {
      mocks: { $t: key => key },
      stubs: { AccordionItem: AccordionStub, 'woot-feature-toggle': true },
    },
  });

const crmSection = wrapper =>
  wrapper
    .findAllComponents(AccordionStub)
    .find(item => item.props('title') === 'CONVERSATION_SIDEBAR.ACCORDION.CRM');

describe('ContactPanel', () => {
  beforeEach(() => {
    state.role = 'agent';
    state.uiSettings = {};
    state.lookupEnabled = false;
    updateUISettings.mockClear();
  });

  it('shows the channel of the conversation in the contact header', () => {
    const wrapper = mountPanel();

    expect(
      wrapper.findComponent({ name: 'ContactInfo' }).props('inbox')
    ).toEqual(INBOX);
  });

  it('groups funnel, cases, follow-ups, seller and AI memory in one CRM section, open by default', () => {
    const wrapper = mountPanel();
    const section = crmSection(wrapper);

    expect(section.props('isOpen')).toBe(true);
    expect(section.props('fixed')).toBe(true);
    const html = section.html();
    const positions = [
      'conversation-funnels-stub',
      'conversation-cases-stub',
      'conversation-followups-stub',
      'contact-owner-stub',
      'contact-ai-memory-stub',
    ].map(tag => html.indexOf(`<${tag}`));
    expect(positions.every(position => position >= 0)).toBe(true);
    expect([...positions].sort((a, b) => a - b)).toEqual(positions);
    expect(
      section.findComponent({ name: 'ContactAiMemory' }).props('contactId')
    ).toBe(5);
    expect(
      section.findComponent({ name: 'ContactOwner' }).props('contactId')
    ).toBe(5);
  });

  it('remembers when the CRM section is closed', async () => {
    const wrapper = mountPanel();

    await crmSection(wrapper).vm.$emit('toggle');

    expect(updateUISettings).toHaveBeenCalledWith({
      is_crm_section_open: false,
    });
  });

  it('keeps the CRM section closed when the user closed it', () => {
    state.uiSettings = { is_crm_section_open: false };
    const wrapper = mountPanel();

    expect(crmSection(wrapper).props('isOpen')).toBe(false);
  });

  it('hides the CRM section from users without an agent role', () => {
    state.role = undefined;
    const wrapper = mountPanel();

    expect(crmSection(wrapper)).toBeUndefined();
  });

  describe('external contact lookup', () => {
    const lookupSection = wrapper =>
      wrapper
        .findAllComponents(AccordionStub)
        .find(item => item.props('title') === 'CRM Exemplo');

    it('stays hidden while the integration is off', () => {
      const wrapper = mountPanel();

      expect(
        wrapper.find('[data-testid="contact-panel-external-lookup"]').exists()
      ).toBe(false);
      expect(lookupSection(wrapper)).toBeUndefined();
    });

    it('shows a fixed section, open by default, right before CRM', () => {
      state.lookupEnabled = true;
      const wrapper = mountPanel();
      const html = wrapper.html();

      expect(lookupSection(wrapper).props('isOpen')).toBe(true);
      expect(lookupSection(wrapper).props('fixed')).toBe(true);
      expect(html.indexOf('contact-panel-external-lookup')).toBeLessThan(
        html.indexOf('contact-panel-crm')
      );
    });

    it('remembers when the section is closed', async () => {
      state.lookupEnabled = true;
      const wrapper = mountPanel();

      await lookupSection(wrapper).vm.$emit('toggle');

      expect(updateUISettings).toHaveBeenCalledWith({
        is_external_lookup_section_open: false,
      });
    });

    it('is not shown to users without an agent role', () => {
      state.lookupEnabled = true;
      state.role = undefined;
      const wrapper = mountPanel();

      expect(lookupSection(wrapper)).toBeUndefined();
    });
  });
});
