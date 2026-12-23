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

// For the specs.
export const forgetOpenrouterModels = () => {
  loading = null;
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
