import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import ModuleUnavailable from '../ModuleUnavailable.vue';
import en from '../../../../i18n/locale/en/accountModules.json';
import ptBR from '../../../../i18n/locale/pt_BR/accountModules.json';

const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));

const mountState = locale =>
  mount(ModuleUnavailable, {
    props: { module: 'support_cases' },
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale,
          messages: { en, pt_BR: ptBR },
        }),
      ],
    },
  });

describe('ModuleUnavailable', () => {
  it('names the module and leads back to the conversations', async () => {
    const wrapper = mountState('en');

    expect(wrapper.text()).toContain('Module not available');
    expect(wrapper.text()).toContain('The Cases module is not turned on');

    await wrapper.find('button').trigger('click');
    expect(push).toHaveBeenCalledWith({ name: 'home' });
  });

  it('speaks Portuguese', () => {
    const text = mountState('pt_BR').text();

    expect(text).toContain(ptBR.ACCOUNT_MODULES.UNAVAILABLE.TITLE);
    expect(text).toContain('Casos');
  });
});
