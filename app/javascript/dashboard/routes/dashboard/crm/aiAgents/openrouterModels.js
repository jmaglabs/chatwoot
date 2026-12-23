import CrmAiAPI from 'dashboard/api/crmAi';

// The chat models of OpenRouter, read once per page for every model picker
// (a public list: no key, no cost). A failed read is tried again next time.
let loading = null;

export const loadOpenrouterModels = () => {
  loading =
    loading ||
    CrmAiAPI.getModels('openrouter')
      .then(({ data }) => (Array.isArray(data?.models) ? data.models : []))
      .catch(error => {
        loading = null;
        throw error;
      });
  return loading;
};

// The OpenRouter models that create images or videos ('image' or 'video'),
// read once per page like the chat models.
const mediaLoading = {};
export const loadOpenrouterMediaModels = kind => {
  mediaLoading[kind] =
    mediaLoading[kind] ||
    CrmAiAPI.getModels('openrouter', kind)
      .then(({ data }) => (Array.isArray(data?.models) ? data.models : []))
      .catch(error => {
        delete mediaLoading[kind];
        throw error;
      });
  return mediaLoading[kind];
};

// For the specs.
export const forgetOpenrouterModels = () => {
  loading = null;
  Object.keys(mediaLoading).forEach(kind => delete mediaLoading[kind]);
};

// "gpt luna" finds "openai/gpt-6-luna": every word in the id or the name.
export const searchModels = (models, text) => {
  const words = String(text || '')
    .toLowerCase()
    .split(/\s+/)
    .filter(Boolean);
  return (models || []).filter(item => {
    const haystack = `${item.id} ${item.name}`.toLowerCase();
    return words.every(word => haystack.includes(word));
  });
};
