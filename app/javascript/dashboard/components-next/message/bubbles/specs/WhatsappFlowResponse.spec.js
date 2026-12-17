import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import WhatsappFlowResponse from '../WhatsappFlowResponse.vue';
import { provideMessageContext } from '../../provider.js';

const mountFlowResponse = flowResponse => {
  const TestHost = defineComponent({
    components: { WhatsappFlowResponse },
    setup() {
      provideMessageContext({
        content: ref('Submitted a flow response'),
        contentAttributes: ref({ whatsappFlowResponse: flowResponse }),
      });
    },
    template: '<WhatsappFlowResponse />',
  });

  const i18n = createI18n({
    legacy: false,
    locale: 'en',
    messages: {
      en: {
        CONVERSATION: {
          WHATSAPP_FLOW_RESPONSE: 'Submitted a flow response',
        },
        WHATSAPP_FLOWS: {
          RESPONSE: {
            TITLE: 'Answered the Flow "{name}"',
            YES: 'Yes',
            NO: 'No',
            COPIED: 'Copied to the contact',
          },
        },
      },
    },
  });

  return mount(TestHost, {
    global: {
      plugins: [i18n],
      stubs: {
        BaseBubble: { template: '<div><slot /></div>' },
      },
    },
  });
};

describe('WhatsappFlowResponse', () => {
  it('renders the submitted fields without exposing the correlation token', () => {
    const wrapper = mountFlowResponse({
      responseJson: {
        flow_token: 'correlation-token',
        rating: 'excellent',
        comments: 'Great support',
        appointment: { day: 'Monday' },
      },
    });
    const labels = wrapper.findAll('dt').map(item => item.text());
    const values = wrapper
      .findAll('dd:not([data-copied-field])')
      .map(item => item.text());

    expect(wrapper.text()).toContain('Submitted a flow response');
    expect(labels).toEqual(['Rating', 'Comments', 'Appointment']);
    expect(values).toEqual([
      'excellent',
      'Great support',
      '{\n  "day": "Monday"\n}',
    ]);
    expect(wrapper.text()).not.toContain('correlation-token');
  });

  it('uses the Flow name, labels, option titles and copied marks', () => {
    const wrapper = mountFlowResponse({
      flowName: 'Cadastro',
      responseJson: {
        flow_token: 'cwflow.1.abc',
        full_name: 'Ana Teste',
        plan: '1_pro',
        accepts: true,
      },
      fieldLabels: { full_name: 'Full name' },
      fieldOptions: { plan: { '1_pro': 'Pro plan' } },
      copiedFields: ['full_name'],
    });

    expect(wrapper.text()).toContain('Answered the Flow "Cadastro"');
    expect(wrapper.findAll('dt').map(item => item.text())).toEqual([
      'Full name',
      'Plan',
      'Accepts',
    ]);
    expect(wrapper.text()).toContain('Pro plan');
    expect(wrapper.text()).toContain('Yes');
    expect(wrapper.findAll('[data-copied-field]')).toHaveLength(1);
  });
});
