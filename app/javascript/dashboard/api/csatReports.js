/* global axios */
import ApiClient from './ApiClient';
import { getReportChannelScope } from '../helper/reportChannelScope';

class CSATReportsAPI extends ApiClient {
  constructor() {
    super('csat_survey_responses', { accountScoped: true });
  }

  get({ page, from, to, user_ids, inbox_id, team_id, rating } = {}) {
    return axios.get(this.url, {
      params: {
        channel_scope: getReportChannelScope(),
        page,
        since: from,
        until: to,
        sort: '-created_at',
        user_ids,
        inbox_id,
        team_id,
        rating,
      },
    });
  }

  download({ from, to, user_ids, inbox_id, team_id, rating } = {}) {
    return axios.get(`${this.url}/download`, {
      params: {
        channel_scope: getReportChannelScope(),
        since: from,
        until: to,
        sort: '-created_at',
        user_ids,
        inbox_id,
        team_id,
        rating,
      },
    });
  }

  getMetrics({ from, to, user_ids, inbox_id, team_id, rating } = {}) {
    // no ratings for metrics
    return axios.get(`${this.url}/metrics`, {
      params: {
        channel_scope: getReportChannelScope(),
        since: from,
        until: to,
        user_ids,
        inbox_id,
        team_id,
        rating,
      },
    });
  }
}

export default new CSATReportsAPI();
