import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import {
  setReportChannelScope,
  DEFAULT_REPORT_CHANNEL_SCOPE,
} from 'dashboard/helper/reportChannelScope';
import SummaryReports from '../SummaryReports.vue';

withFullI18n('pt_BR');

// Fictitious inboxes: one chat channel and one email inbox.
const inboxes = [
  { id: 1, name: 'Site', channel_type: 'Channel::WebWidget' },
  { id: 2, name: 'Contato por e-mail', channel_type: 'Channel::Email' },
];

const mountInboxSummary = () => {
  const store = createStore({
    getters: {
      'inboxes/getInboxes': () => inboxes,
      'summaryReports/getInboxSummaryReports': () => [
        { id: 1, conversationsCount: 4 },
        { id: 2, conversationsCount: 3 },
      ],
      'summaryReports/getUIFlags': () => ({}),
    },
    actions: {
      'inboxes/get': () => {},
      'summaryReports/fetchInboxSummaryReports': () => {},
    },
  });
  return mount(SummaryReports, {
    props: {
      type: 'inbox',
      getterKey: 'inboxes/getInboxes',
      actionKey: 'summaryReports/fetchInboxSummaryReports',
      summaryKey: 'summaryReports/getInboxSummaryReports',
      fetchItemsKey: 'inboxes/get',
    },
    global: {
      plugins: [store],
      stubs: { OverviewReportFilters: true, SummaryReportLink: true },
    },
  });
};

describe('SummaryReports by inbox', () => {
  afterEach(() => setReportChannelScope(DEFAULT_REPORT_CHANNEL_SCOPE));

  it('leaves email inboxes out of "Canais"', async () => {
    setReportChannelScope('channels');
    const wrapper = mountInboxSummary();
    await flushPromises();

    expect(wrapper.findAll('tbody tr')).toHaveLength(1);
  });

  it('lists only email inboxes in "E-mail" and every inbox in "Todos"', async () => {
    setReportChannelScope('email');
    let wrapper = mountInboxSummary();
    await flushPromises();
    expect(wrapper.findAll('tbody tr')).toHaveLength(1);

    setReportChannelScope('all');
    wrapper = mountInboxSummary();
    await flushPromises();
    expect(wrapper.findAll('tbody tr')).toHaveLength(2);
  });
});
