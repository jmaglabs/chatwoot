import { shallowMount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import MacroProperties from '../MacroProperties.vue';

withFullI18n();

const mountComponent = (props, { shortCodeError = false } = {}) =>
  shallowMount(MacroProperties, {
    props: {
      macroName: 'Close conversation',
      macroVisibility: 'personal',
      ...props,
    },
    global: {
      provide: {
        v$: {
          macro: {
            name: {
              $error: false,
            },
            short_code: {
              $error: shortCodeError,
            },
          },
        },
      },
      stubs: {
        WootInput: true,
        NextButton: true,
        Icon: true,
      },
    },
  });

describe('MacroProperties.vue', () => {
  it('allows administrators to select public visibility', async () => {
    const wrapper = mountComponent({ canManagePublicMacros: true });
    const publicButton = wrapper.findAll('button')[0];

    await publicButton.trigger('click');

    expect(publicButton.attributes('disabled')).toBeUndefined();
    expect(wrapper.emitted('update:visibility')?.[0]).toEqual(['global']);
  });

  it('disables public visibility for agents with helper copy', async () => {
    const wrapper = mountComponent({ canManagePublicMacros: false });
    const publicButton = wrapper.findAll('button')[0];

    await publicButton.trigger('click');

    expect(publicButton.attributes('disabled')).toBeDefined();
    expect(wrapper.emitted('update:visibility')).toBeUndefined();
    expect(wrapper.text()).toContain(
      'Only administrators can create public macros.'
    );
  });

  it('keeps existing public macros visibly selected when public is disabled', () => {
    const wrapper = mountComponent({
      canManagePublicMacros: false,
      macroVisibility: 'global',
    });

    expect(wrapper.findComponent({ name: 'Icon' }).exists()).toBe(true);
  });

  it('shows existing public macros as read-only for agents', async () => {
    const wrapper = mountComponent({
      canManagePublicMacros: false,
      macroVisibility: 'global',
      readOnly: true,
    });
    const [publicButton, privateButton] = wrapper.findAll('button');

    await privateButton.trigger('click');

    expect(publicButton.attributes('disabled')).toBeDefined();
    expect(privateButton.attributes('disabled')).toBeDefined();
    expect(wrapper.emitted('update:visibility')).toBeUndefined();
    expect(wrapper.text()).toContain(
      'Only administrators can edit public macros.'
    );
  });

  describe('shortcut', () => {
    const shortcutInput = wrapper =>
      wrapper.findAllComponents({ name: 'WootInput' })[1];

    it('shows the shortcut with its help and passes changes on', async () => {
      const wrapper = mountComponent({ macroShortCode: 'close' });
      const input = shortcutInput(wrapper);

      expect(input.attributes('model-value')).toBe('close');
      expect(input.attributes('label')).toBe('Shortcut');
      expect(input.attributes('help-text')).toBe(
        'Optional. In a conversation, type / and the shortcut to run this macro.'
      );

      await input.vm.$emit('update:modelValue', 'bye');

      expect(wrapper.emitted('update:shortCode')).toEqual([['bye']]);
    });

    it('says why a shortcut is too short', () => {
      const wrapper = mountComponent({}, { shortCodeError: true });

      expect(shortcutInput(wrapper).attributes('error')).toBe(
        'The shortcut needs at least 2 characters.'
      );
    });

    it('keeps the shortcut of a read-only macro unchanged', async () => {
      const wrapper = mountComponent({ readOnly: true, macroShortCode: 'x1' });

      await shortcutInput(wrapper).vm.$emit('update:modelValue', 'bye');

      expect(wrapper.emitted('update:shortCode')).toBeUndefined();
    });
  });
});
