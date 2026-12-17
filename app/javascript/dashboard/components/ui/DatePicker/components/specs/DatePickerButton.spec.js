import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import DatePickerButton from '../DatePickerButton.vue';

withFullI18n('pt_BR');

const mountButton = props =>
  mount(DatePickerButton, {
    props: { selectedRange: 'last7days', ...props },
    global: { directives: { tooltip: {} } },
  });

describe('DatePickerButton', () => {
  it('shows the period in the interface language', () => {
    const wrapper = mountButton({
      selectedStartDate: new Date(2026, 11, 10),
      selectedEndDate: new Date(2026, 11, 17),
    });

    expect(wrapper.text()).toContain('Últimos 7 dias');
    // Intl puts thin spaces around the dash.
    expect(wrapper.text()).toMatch(/10\s–\s17 de dez\. de 2026/);
    expect(wrapper.text()).not.toMatch(/Dec/);
  });

  it('asks for a period when the dates are missing', () => {
    const wrapper = mountButton({
      selectedStartDate: new Date('invalid'),
      selectedEndDate: new Date('invalid'),
    });

    expect(wrapper.text()).toContain('Intervalo de data');
  });
});
