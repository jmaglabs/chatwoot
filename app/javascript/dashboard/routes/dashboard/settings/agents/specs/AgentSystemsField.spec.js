import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/accountSystems.json';
import AgentSystemsField from '../AgentSystemsField.vue';

const mountField = props =>
  mount(AgentSystemsField, {
    props,
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
        }),
      ],
    },
  });

const box = (wrapper, name) =>
  wrapper.get(`[data-agent-system="${name}"] input`);
const chosen = wrapper => wrapper.emitted('update:modelValue').at(-1)[0];

describe('AgentSystemsField', () => {
  it('shows one box per system, with what each one opens', () => {
    const wrapper = mountField({ modelValue: ['chat', 'social'] });

    expect(wrapper.get('legend').text()).toBe('Sistemas');
    expect(wrapper.text()).toContain(
      'O que esta pessoa pode abrir depois de entrar.'
    );
    expect(wrapper.text()).toContain('Chat');
    expect(wrapper.text()).toContain('Redes sociais');
    expect(wrapper.text()).toContain('Google Business');
    expect(box(wrapper, 'chat').element.checked).toBe(true);
    expect(box(wrapper, 'social').element.checked).toBe(true);
    expect(wrapper.find('[data-agent-systems-error]').exists()).toBe(false);
  });

  it('marks only the systems the person has', () => {
    const wrapper = mountField({ modelValue: ['social'] });

    expect(box(wrapper, 'chat').element.checked).toBe(false);
    expect(box(wrapper, 'social').element.checked).toBe(true);
  });

  it('takes a system out', async () => {
    const wrapper = mountField({ modelValue: ['chat', 'social'] });

    await box(wrapper, 'chat').setValue(false);

    expect(chosen(wrapper)).toEqual(['social']);
  });

  it('gives a system back, in the order of the choice', async () => {
    const wrapper = mountField({ modelValue: ['social'] });

    await box(wrapper, 'chat').setValue(true);

    expect(chosen(wrapper)).toEqual(['chat', 'social']);
  });

  it('asks for at least one system', async () => {
    const wrapper = mountField({ modelValue: ['social'] });

    await box(wrapper, 'social').setValue(false);
    expect(chosen(wrapper)).toEqual([]);
    await wrapper.setProps({ modelValue: [] });

    const error = wrapper.get('[data-agent-systems-error]');
    expect(error.text()).toBe('Escolha pelo menos um sistema.');
    expect(error.attributes('role')).toBe('alert');
  });

  it('shows every system, locked, for an administrator', async () => {
    const wrapper = mountField({
      modelValue: ['social'],
      isAdministrator: true,
    });

    ['chat', 'social'].forEach(name => {
      expect(box(wrapper, name).element.checked).toBe(true);
      expect(box(wrapper, name).element.disabled).toBe(true);
    });
    expect(wrapper.text()).toContain(
      'Administradores sempre têm todos os sistemas.'
    );
    expect(wrapper.text()).not.toContain('O que esta pessoa pode abrir');
    // The choice made for the agent is not thrown away.
    expect(wrapper.emitted('update:modelValue')).toBeUndefined();

    await wrapper.setProps({ isAdministrator: false });
    expect(box(wrapper, 'chat').element.checked).toBe(false);
    expect(box(wrapper, 'chat').element.disabled).toBe(false);
  });

  it('does not complain about an administrator with an empty choice', () => {
    const wrapper = mountField({ modelValue: [], isAdministrator: true });

    expect(wrapper.find('[data-agent-systems-error]').exists()).toBe(false);
  });
});
