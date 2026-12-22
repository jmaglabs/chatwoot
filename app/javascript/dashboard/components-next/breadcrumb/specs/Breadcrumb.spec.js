import { mount } from '@vue/test-utils';
import Breadcrumb from '../Breadcrumb.vue';

const LONG_NAME = 'Maria Aparecida dos Santos Albuquerque de Oliveira Exemplo';

describe('Breadcrumb', () => {
  // 320 px: a long contact name on the last item wraps instead of being cut.
  it('shows the whole name of the current page', () => {
    const wrapper = mount(Breadcrumb, {
      props: { items: [{ label: 'Contatos' }, { label: LONG_NAME }] },
    });
    const current = wrapper.findAll('li').at(-1).find('span span');

    expect(current.text()).toBe(LONG_NAME);
    expect(current.classes()).not.toContain('truncate');
    expect(wrapper.find('nav').classes()).not.toContain('h-8');
  });

  it('keeps the earlier items as buttons that emit the click', async () => {
    const wrapper = mount(Breadcrumb, {
      props: { items: [{ label: 'Contatos' }, { label: LONG_NAME }] },
    });

    await wrapper.find('button').trigger('click');
    expect(wrapper.emitted('click')[0]).toEqual([{ label: 'Contatos' }, 0]);
  });
});
