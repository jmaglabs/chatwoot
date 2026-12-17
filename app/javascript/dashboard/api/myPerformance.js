/* global axios */
import ApiClient from './ApiClient';

// "Meu desempenho" of the Visão geral: the server always answers with the
// signed-in user's own numbers, there is no user id to send.
class MyPerformanceAPI extends ApiClient {
  constructor() {
    super('my_performance', { accountScoped: true });
  }

  get(period) {
    return axios.get(this.url, { params: { period } });
  }

  getRatings(period, page = 1) {
    return axios.get(`${this.url}/ratings`, { params: { period, page } });
  }
}

export default new MyPerformanceAPI();
