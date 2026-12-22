import { mount } from '@vue/test-utils';
import DropdownMenu from '../DropdownMenu.vue';

const menuItems = [
  {
    label: 'Atendimento (atendimento.filial.exemplo@suporte-exemplo.com.br)',
    action: 'inbox',
    value: 1,
  },
];

const labelOf = wrapper => wrapper.find('button span.text-sm');

describe('DropdownMenu', () => {
  it('cuts long labels on one line by default', () => {
    const wrapper = mount(DropdownMenu, { props: { menuItems } });

    expect(labelOf(wrapper).classes()).toContain('truncate');
    expect(wrapper.find('button').classes()).toContain('h-8');
  });

  // 320 px: with wrapLabels, a long e-mail goes to the next line instead of being cut.
  it('wraps long labels when asked', () => {
    const wrapper = mount(DropdownMenu, {
      props: { menuItems, wrapLabels: true },
    });

    expect(labelOf(wrapper).classes()).not.toContain('truncate');
    expect(labelOf(wrapper).classes()).toContain('[overflow-wrap:anywhere]');
    expect(wrapper.find('button').classes()).not.toContain('h-8');
    expect(wrapper.find('button').classes()).toContain('min-h-8');
  });

  it('keeps an extra label class', () => {
    const wrapper = mount(DropdownMenu, {
      props: { menuItems, wrapLabels: true, labelClass: 'text-n-ruby-11' },
    });

    expect(labelOf(wrapper).classes()).toContain('text-n-ruby-11');
  });
});
