/* global axios */
import ApiClient from './ApiClient';

// "Minhas avaliações" of the Visão geral: the server always answers with the
// ratings of the signed-in person, there is no user id to send.
class MyEvaluationsAPI extends ApiClient {
  constructor() {
    super('crm/my_evaluations', { accountScoped: true });
  }

  get(page = 1) {
    return axios.get(this.url, { params: { page } });
  }
}

export default new MyEvaluationsAPI();
