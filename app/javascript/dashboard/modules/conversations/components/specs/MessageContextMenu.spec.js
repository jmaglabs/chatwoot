import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import MessageContextMenu from '../MessageContextMenu.vue';

withFullI18n();

const mountMenu = (enabledOptions, extraStubs = {}) =>
  mount(MessageContextMenu, {
    props: {
      message: { id: 1, content: 'Hello', conversation_id: 2 },
      isOpen: true,
      enabledOptions,
      contextMenuPosition: { x: 10, y: 20 },
      hideButton: true,
    },
    global: {
      mocks: {
        $store: {
          getters: {
            'accounts/getAccount': () => ({}),
            getCurrentAccountId: 1,
            getUISettings: {},
          },
        },
      },
      stubs: {
        ContextMenu: { template: '<div><slot /></div>' },
        AddCannedModal: true,
        ReportCaptainMessageDialog: true,
        NextButton: true,
        FluentIcon: true,
        ...extraStubs,
      },
    },
  });

const menuItem = (wrapper, label) =>
  wrapper.findAll('.menu').find(item => item.text() === label);

describe('MessageContextMenu', () => {
  it('offers forward email first and emits it on click', async () => {
    const wrapper = mountMenu({ forwardEmail: true, copy: true });
    const labels = wrapper.findAll('.menu').map(item => item.text());

    expect(labels.slice(0, 2)).toEqual(['Forward email', 'Copy']);

    await menuItem(wrapper, 'Forward email').trigger('click');

    expect(wrapper.emitted('forwardEmail')).toHaveLength(1);
    expect(wrapper.emitted('close')).toHaveLength(1);
  });

  it('starts with the reactions when the team can react', async () => {
    const wrapper = mountMenu({ copy: true, react: true });
    const options = wrapper.findAll('[data-test-id="reaction-option"]');
    expect(options).toHaveLength(6);

    await options[1].trigger('click');
    expect(wrapper.emitted('react')).toEqual([['❤️']]);
    expect(wrapper.emitted('close')).toHaveLength(1);
  });

  it('gives the room of the menu to the full list of emojis', async () => {
    const wrapper = mountMenu(
      { copy: true, react: true },
      { EmojiIconPicker: true }
    );
    await wrapper.get('[data-test-id="reaction-more"]').trigger('click');
    expect(menuItem(wrapper, 'Copy')).toBeUndefined();
    expect(wrapper.findAll('[data-test-id="reaction-option"]')).toHaveLength(6);
  });

  it('has no reactions when the team can not react', () => {
    const wrapper = mountMenu({ copy: true });
    expect(wrapper.find('[data-test-id="reaction-option"]').exists()).toBe(
      false
    );
  });

  it('hides forward email when it is not enabled', () => {
    const wrapper = mountMenu({ copy: true });

    expect(menuItem(wrapper, 'Forward email')).toBeUndefined();
    expect(menuItem(wrapper, 'Copy')).toBeDefined();
  });
});

describe('MessageContextMenu details', () => {
  it('offers "View message details" only when enabled', () => {
    expect(
      menuItem(mountMenu({ copy: true }), 'View message details')
    ).toBeUndefined();
    expect(
      menuItem(mountMenu({ details: true }), 'View message details')
    ).toBeDefined();
  });

  it('closes the menu and opens the details dialog on click', async () => {
    const open = vi.fn();
    const wrapper = mountMenu(
      { details: true },
      {
        MessageDetailsDialog: {
          name: 'MessageDetailsDialog',
          props: ['conversationId', 'messageId'],
          template: '<div data-details />',
          methods: { open },
        },
      }
    );

    expect(wrapper.find('[data-details]').exists()).toBe(false);

    await menuItem(wrapper, 'View message details').trigger('click');
    await flushPromises();

    expect(wrapper.emitted('close')).toHaveLength(1);
    const dialog = wrapper.findComponent({ name: 'MessageDetailsDialog' });
    expect(dialog.props()).toEqual({ conversationId: 2, messageId: 1 });
    expect(open).toHaveBeenCalled();
  });
});
