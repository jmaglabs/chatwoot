import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import EmailMeta from '../EmailMeta.vue';
import { provideMessageContext } from '../../../provider.js';

// Fictional data only.
const mountMeta = email => {
  const Host = defineComponent({
    components: { EmailMeta },
    setup() {
      provideMessageContext({
        contentAttributes: ref({ email }),
        status: ref('sent'),
        sender: ref({ name: 'Ana Exemplo', email: 'ana@exemplo.test' }),
      });
    },
    template: '<EmailMeta />',
  });
  return mount(Host);
};

const field = (wrapper, name) =>
  wrapper.get(`[data-email-field="${name}"]`).text().replace(/\s+/g, ' ');

describe('EmailMeta', () => {
  it('labels every header line, From included', () => {
    const wrapper = mountMeta({
      from: ['ana@exemplo.test'],
      to: ['vendas@empresa.test'],
      cc: ['financeiro@empresa.test', 'diretoria@empresa.test'],
      subject: 'Proposta de orçamento para o segundo semestre',
    });

    expect(field(wrapper, 'from')).toBe(
      'EMAIL_HEADER.FROM: Ana Exemplo <ana@exemplo.test>'
    );
    expect(field(wrapper, 'to')).toBe('EMAIL_HEADER.TO: vendas@empresa.test');
    expect(field(wrapper, 'cc')).toBe(
      'EMAIL_HEADER.CC: financeiro@empresa.test, diretoria@empresa.test'
    );
    expect(field(wrapper, 'subject')).toBe(
      'EMAIL_HEADER.SUBJECT: Proposta de orçamento para o segundo semestre'
    );
  });

  it('wraps long addresses instead of cutting them', () => {
    const wrapper = mountMeta({
      from: ['outro@exemplo.test'],
      to: ['uma.caixa.de.email.muito.longa.para.teste@empresa-ficticia.test'],
    });

    ['from', 'to'].forEach(name => {
      const classes = wrapper.get(`[data-email-field="${name}"]`).classes();
      expect(classes).toContain('[overflow-wrap:anywhere]');
      expect(classes).not.toContain('truncate');
    });
    expect(field(wrapper, 'from')).toBe(
      'EMAIL_HEADER.FROM: outro@exemplo.test'
    );
  });

  it('hides lines that are empty', () => {
    const wrapper = mountMeta({ from: ['ana@exemplo.test'] });

    expect(wrapper.find('[data-email-field="cc"]').exists()).toBe(false);
    expect(wrapper.find('[data-email-field="subject"]').exists()).toBe(false);
  });
});
