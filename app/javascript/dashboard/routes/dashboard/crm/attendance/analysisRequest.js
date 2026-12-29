import { ref } from 'vue';

// "Analisar com IA" in the conversation menu opens "Avaliações" in the contact
// panel, where the analysis runs and shows (ConversationAiAnalysis). The panel
// may still be closed at the click, so the request waits here until it opens.
// It costs money: one nobody took at once is dropped, never run later.
const VALID_FOR = 10000;

const request = ref(null);

export const requestAnalysis = conversationId => {
  request.value = { id: String(conversationId), at: Date.now() };
};

// True once for the conversation it was asked for.
export const takeAnalysisRequest = conversationId => {
  const asked = request.value;
  if (!asked) return false;
  request.value = null;
  return (
    asked.id === String(conversationId) && Date.now() - asked.at < VALID_FOR
  );
};

export const analysisRequest = request;
