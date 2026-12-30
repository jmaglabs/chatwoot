/* global axios */
import ApiClient from './ApiClient';

// "Responder todos com IA" of the page "Comentários": what it would cost, the
// run going on and the confirmation that starts it.
class InstagramCommentReplyAllAPI extends ApiClient {
  constructor() {
    super('instagram_comment_reply_all', { accountScoped: true });
  }

  get({ inboxId }) {
    return axios.get(this.url, { params: { inbox_id: inboxId } });
  }

  // count: the replies the person saw and confirmed.
  start({ inboxId, count }) {
    return axios.post(this.url, { inbox_id: inboxId, count });
  }

  cancel({ inboxId }) {
    return axios.delete(this.url, { params: { inbox_id: inboxId } });
  }
}

export default new InstagramCommentReplyAllAPI();
