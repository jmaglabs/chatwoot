/* global axios */
import ApiClient from './ApiClient';
import { getReportChannelScope } from '../helper/reportChannelScope';

class LiveReportsAPI extends ApiClient {
  constructor() {
    super('live_reports', { accountScoped: true, apiVersion: 'v2' });
  }

  getConversationMetric(params = {}) {
    return axios.get(`${this.url}/conversation_metrics`, {
      params: { ...params, channel_scope: getReportChannelScope() },
    });
  }

  getGroupedConversations({ groupBy } = { groupBy: 'assignee_id' }) {
    return axios.get(`${this.url}/grouped_conversation_metrics`, {
      params: {
        channel_scope: getReportChannelScope(),
        group_by: groupBy,
      },
    });
  }
}

export default new LiveReportsAPI();
