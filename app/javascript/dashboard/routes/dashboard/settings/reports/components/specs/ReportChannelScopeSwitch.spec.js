import { mount } from '@vue/test-utils';
import ReportChannelScopeSwitch from '../ReportChannelScopeSwitch.vue';
import {
  reportChannelScope,
  setReportChannelScope,
} from 'dashboard/helper/reportChannelScope';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

describe('ReportChannelScopeSwitch', () => {
  beforeEach(() => setReportChannelScope('channels'));

  it('shows Canais / E-mail / Todos and changes the report scope', async () => {
    const wrapper = mount(ReportChannelScopeSwitch);
    const buttons = wrapper.findAll('button');

    expect(buttons.map(button => button.text())).toEqual([
      'REPORT_CHANNEL_SCOPE.CHANNELS',
      'REPORT_CHANNEL_SCOPE.EMAIL',
      'REPORT_CHANNEL_SCOPE.ALL',
    ]);

    await buttons[1].trigger('click');
    expect(reportChannelScope.value).toBe('email');

    await buttons[2].trigger('click');
    expect(reportChannelScope.value).toBe('all');
  });
});
