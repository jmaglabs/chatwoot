/* global axios */

import ApiClient from './ApiClient';

class CustomRole extends ApiClient {
  constructor() {
    super('custom_roles', { accountScoped: true });
  }

  // replacementRole: where the people of the role go, 'agent' or a role id.
  delete(id, replacementRole) {
    return axios.delete(`${this.url}/${id}`, {
      params: { replacement_role: replacementRole },
    });
  }
}

export default new CustomRole();
