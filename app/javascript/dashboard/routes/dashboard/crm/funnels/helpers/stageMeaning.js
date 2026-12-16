import { NO_VALUE, ROUTABLE_EVENTS, STAGE_MEANINGS } from './constants';

const chosen = value => value !== '' && value !== null && value !== undefined;

// Select value for a saved meaning: empty when there is none, so the select
// shows "Selecione…" instead of a preselected option.
export const meaningFormValue = meaning =>
  STAGE_MEANINGS.includes(meaning) ? meaning : '';

// Meaning sent to the API: null for "none" or no choice.
export const meaningPayload = value =>
  chosen(value) && value !== NO_VALUE && STAGE_MEANINGS.includes(value)
    ? value
    : null;

export const aiDescriptionPayload = value => (value || '').trim() || null;

// One select value per event: the saved stage id, or empty.
export const routesFormValues = (eventRoutes, stages) => {
  const stageIds = (stages || []).map(stage => stage.id);
  return Object.fromEntries(
    ROUTABLE_EVENTS.map(event => {
      const stageId = Number((eventRoutes || {})[event]);
      return [event, stageIds.includes(stageId) ? stageId : ''];
    })
  );
};

// Map sent to the API: only the events with a stage; "do nothing" is left out.
export const routesPayload = values =>
  Object.fromEntries(
    ROUTABLE_EVENTS.filter(
      event => chosen(values[event]) && values[event] !== NO_VALUE
    ).map(event => [event, Number(values[event])])
  );
