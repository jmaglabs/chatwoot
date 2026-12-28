/* global axios */
import ApiClient from './ApiClient';

// The photos and videos of the "Biblioteca".
class SocialFilesAPI extends ApiClient {
  constructor() {
    super('social/files', { accountScoped: true });
  }

  get({ signal, ...params } = {}) {
    return axios.get(this.url, { params, signal });
  }

  // measures: { width, height, duration_ms } of a video.
  upload({ file, collectionIds = [], measures = {}, onUploadProgress }) {
    const form = new FormData();
    form.append('file', file);
    collectionIds.forEach(id => form.append('collection_ids[]', id));
    Object.entries(measures).forEach(([key, value]) => form.append(key, value));
    return axios.post(this.url, form, { onUploadProgress });
  }

  uses(id) {
    return axios.get(`${this.url}/${id}/uses`);
  }
}

export default new SocialFilesAPI();
