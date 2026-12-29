import { shallowMount } from '@vue/test-utils';
import { computed, nextTick, ref } from 'vue';
import ContactPanel from '../ContactPanel.vue';

const denied = vi.hoisted(() => new Set());
const { state, updateUISettings, toggleSidebarUIState } = vi.hoisted(() => ({
  state: {
    role: 'agent',
    uiSettings: {},
    lookupEnabled: false,
    leadsOn: true,
    aiOn: true,
    order: [{ name: 'crm' }, { name: 'conversation_actions' }],
  },
  updateUISettings: vi.fn(),
  toggleSidebarUIState: vi.fn(),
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
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    isCloudFeatureEnabled: () => false,
    isModuleOn: flag =>
      ({ crm_leads: state.leadsOn, ai_agents: state.aiOn })[flag] ?? true,
  }),
}));
// Renders each item of the drag-to-reorder list.
vi.mock('vuedraggable', () => ({
  default: {
    name: 'DraggableStub',
    props: { list: Array },
    template:
      '<div><template v-for="element in list" :key="element.name"><slot name="item" :element="element" /></template></div>',
  },
}));
vi.mock('dashboard/composables/useSessionVerification', () => ({
  useSessionVerification: () => ({ isUnverifiedSession: ref(false) }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    uiSettings: computed(() => state.uiSettings),
    updateUISettings,
    isContactSidebarItemOpen: key => !!state.uiSettings[key],
    conversationSidebarItemsOrder: computed(() => state.order),
    toggleSidebarUIState,
    isOnExpandedLayout: ref(false),
  }),
}));

const AccordionStub = {
  name: 'AccordionItem',
  props: { title: String, isOpen: Boolean, fixed: Boolean },
  emits: ['toggle'],
  template:
    '<section :data-title="title" :data-open="String(isOpen)"><slot name="button" /><slot v-if="isOpen" /></section>',
};

const mountPanel = () =>
  shallowMount(ContactPanel, {
    props: { conversationId: 12, inboxId: 3 },
    global: {
      mocks: { $t: key => key },
      stubs: {
        AccordionItem: AccordionStub,
        DraggableStub: false,
        'woot-feature-toggle': true,
      },
    },
  });

const crmSection = wrapper =>
  wrapper
    .findAllComponents(AccordionStub)
    .find(item => item.props('title') === 'CONVERSATION_SIDEBAR.ACCORDION.CRM');

describe('ContactPanel', () => {
  beforeEach(() => {
    denied.clear();
    state.role = 'agent';
    state.uiSettings = {};
    state.lookupEnabled = false;
    state.leadsOn = true;
    state.aiOn = true;
    state.order = [{ name: 'crm' }, { name: 'conversation_actions' }];
    updateUISettings.mockClear();
    toggleSidebarUIState.mockClear();
  });

  it('shows the channel of the conversation in the contact header', () => {
    const wrapper = mountPanel();

    expect(
      wrapper.findComponent({ name: 'ContactInfo' }).props('inbox')
    ).toEqual(INBOX);
  });

  it('groups funnel, cases, follow-ups and AI memory in one CRM section, open by default', async () => {
    const wrapper = mountPanel();
    await nextTick();
    const section = crmSection(wrapper);

    expect(section.props('isOpen')).toBe(true);
    expect(section.props('fixed')).toBe(false);
    const html = section.html();
    const positions = [
      'conversation-funnels-stub',
      'conversation-cases-stub',
      'conversation-followups-stub',
      'contact-ai-memory-stub',
    ].map(tag => html.indexOf(`<${tag}`));
    expect(positions.every(position => position >= 0)).toBe(true);
    expect([...positions].sort((a, b) => a - b)).toEqual(positions);
    expect(
      section.findComponent({ name: 'ContactAiMemory' }).props('contactId')
    ).toBe(5);
    // The seller (contact owner) is no longer part of the conversation.
    expect(section.findComponent({ name: 'ContactOwner' }).exists()).toBe(
      false
    );
    expect(html).not.toContain('contact-owner');
  });

  it('remembers when the CRM section is closed', async () => {
    const wrapper = mountPanel();
    await nextTick();

    await crmSection(wrapper).vm.$emit('toggle');

    expect(updateUISettings).toHaveBeenCalledWith({
      is_crm_section_open: false,
    });
  });

  it('keeps the CRM section closed when the user closed it', async () => {
    state.uiSettings = { is_crm_section_open: false };
    const wrapper = mountPanel();
    await nextTick();

    expect(crmSection(wrapper).props('isOpen')).toBe(false);
  });

  it('hides the CRM section from users without an agent role', async () => {
    state.role = undefined;
    const wrapper = mountPanel();
    await nextTick();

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

    it('shows a fixed section, open by default, right before CRM', async () => {
      state.lookupEnabled = true;
      const wrapper = mountPanel();
      await nextTick();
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
  describe('marks section', () => {
    const marksSection = wrapper =>
      wrapper
        .findAllComponents(AccordionStub)
        .find(item => item.props('title') === 'CONTACT_PANEL.MARKS');

    // The list is filled once the panel is mounted.
    const mountWithList = async () => {
      const wrapper = mountPanel();
      await nextTick();
      return wrapper;
    };

    beforeEach(() => {
      state.order = [
        { name: 'contact_marks' },
        { name: 'conversation_actions' },
      ];
    });

    it('is a regular section of the list, closed by default, with the tags of the marks', async () => {
      const wrapper = await mountWithList();
      const section = marksSection(wrapper);

      expect(section.props('isOpen')).toBe(false);
      expect(section.props('fixed')).toBe(false);
      const summary = section.findComponent({ name: 'ContactMarksSummary' });
      expect(summary.props()).toEqual({ contactId: 5, showLead: true });
      expect(
        section.findComponent({ name: 'ContactLeadToggle' }).exists()
      ).toBe(false);
    });

    it('follows the order of the list', async () => {
      state.order = [
        { name: 'conversation_actions' },
        { name: 'contact_marks' },
      ];
      const html = (await mountWithList()).html();

      expect(html.indexOf('CONTACT_PANEL.MARKS')).toBeGreaterThan(
        html.indexOf('CONVERSATION_SIDEBAR.ACCORDION.CONVERSATION_ACTIONS')
      );
    });

    it('shows the switches when open, without the tags', async () => {
      state.uiSettings = { is_contact_marks_open: true };
      const section = marksSection(await mountWithList());

      expect(
        section.findComponent({ name: 'ContactLeadToggle' }).props('contactId')
      ).toBe(5);
      expect(
        section
          .findComponent({ name: 'ContactOptOutToggle' })
          .props('contactId')
      ).toBe(5);
      expect(
        section
          .findComponent({ name: 'ContactBlacklistToggle' })
          .props('contactId')
      ).toBe(5);
      expect(
        section.findComponent({ name: 'ContactMarksSummary' }).exists()
      ).toBe(false);
    });

    it('hides the lead switch when the leads module is off', async () => {
      state.leadsOn = false;
      state.uiSettings = { is_contact_marks_open: true };
      const section = marksSection(await mountWithList());

      expect(
        section.findComponent({ name: 'ContactLeadToggle' }).exists()
      ).toBe(false);
      expect(
        section.findComponent({ name: 'ContactOptOutToggle' }).exists()
      ).toBe(true);
    });

    it('remembers when it is opened', async () => {
      const wrapper = await mountWithList();

      await marksSection(wrapper).vm.$emit('toggle');

      expect(toggleSidebarUIState.mock.calls[0][0]).toBe(
        'is_contact_marks_open'
      );
    });
  });

  describe('ratings section', () => {
    const mountRatings = async () => {
      state.order = [{ name: 'conversation_ratings' }];
      const wrapper = mountPanel();
      await nextTick();
      return wrapper
        .findAllComponents(AccordionStub)
        .find(item => item.props('title') === 'ACTIVITY_LOG.PANEL.TITLE');
    };

    it('is open by default, with the ratings of the conversation', async () => {
      const section = await mountRatings();

      expect(section.props('isOpen')).toBe(true);
      expect(
        section
          .findComponent({ name: 'ConversationRatings' })
          .props('conversationId')
      ).toBe(12);

      await section.vm.$emit('toggle');
      expect(updateUISettings).toHaveBeenCalledWith({
        is_conversation_ratings_open: false,
      });
    });

    it('stays closed when the user closed it', async () => {
      state.uiSettings = { is_conversation_ratings_open: false };

      expect((await mountRatings()).props('isOpen')).toBe(false);
    });

    it('is not there without the AI module', async () => {
      state.aiOn = false;

      expect(await mountRatings()).toBeUndefined();
    });
  });

  it('hides the funnels from who does not see the CRM', async () => {
    denied.add('crm_view');
    const wrapper = mountPanel();
    await nextTick();

    const html = crmSection(wrapper).html();
    expect(html).not.toContain('<conversation-funnels-stub');
    expect(html).toContain('<conversation-cases-stub');
  });
});
