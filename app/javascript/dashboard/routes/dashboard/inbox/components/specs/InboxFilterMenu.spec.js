import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import InboxFilterMenu from '../InboxFilterMenu.vue';

withFullI18n('pt_BR');

const mountMenu = (props = {}) =>
  mount(InboxFilterMenu, {
    props,
    global: { stubs: { Icon: true, ChannelIcon: true, Checkbox: true } },
  });

describe('InboxFilterMenu', () => {
  it('lists the views of the notifications under "Mostrar"', () => {
    const wrapper = mountMenu();

    expect(wrapper.text()).toContain('Mostrar');
    expect(wrapper.findAll('[data-tab]').map(item => item.text())).toEqual([
      'Tudo',
      'Conversas',
      'E-mails',
      'Menções',
      'Atribuídas a mim',
      'Não lidas',
    ]);
    expect(wrapper.get('[data-tab="all"]').attributes('aria-pressed')).toBe(
      'true'
    );
  });

  it('picks a view and offers to clear it', async () => {
    const wrapper = mountMenu({ tab: 'unread' });

    expect(wrapper.get('[data-tab="unread"]').attributes('aria-pressed')).toBe(
      'true'
    );
    expect(wrapper.text()).toContain('Limpar filtros');
    await wrapper.get('[data-tab="assigned"]').trigger('click');

    expect(wrapper.emitted('update:tab')).toEqual([['assigned']]);
  });

  it('offers nothing to clear on "Tudo" without filters', () => {
    expect(mountMenu().text()).not.toContain('Limpar filtros');
  });
});
