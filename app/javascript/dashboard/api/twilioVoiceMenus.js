/* global axios */
import ApiClient from './ApiClient';

// Configurações > Menus de atendimento: the menus by keys of the "Ligação (Twilio)" inboxes (administrators only).
class TwilioVoiceMenusAPI extends ApiClient {
  constructor() {
    super('twilio_voice_menus', { accountScoped: true });
  }

  createMenu(menu) {
    return this.create({ twilio_voice_menu: menu });
  }

  updateMenu(id, menu) {
    return this.update(id, { twilio_voice_menu: menu });
  }

  duplicate(id) {
    return axios.post(`${this.url}/${id}/duplicate`);
  }
}

export default new TwilioVoiceMenusAPI();
