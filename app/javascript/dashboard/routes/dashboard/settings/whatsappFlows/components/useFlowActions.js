import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import { alertFlowError } from './helpers';

// Publish, deprecate and delete of one Flow, each after a confirmation dialog
// (publish and deprecate cannot be undone on Meta). Used by the list rows and
// by the Flow view. Bind `confirmDialog` to a <Dialog type="alert"> and call
// `runAction` on its confirm.
const ACTIONS = {
  publish: {
    prefix: 'PUBLISH',
    call: flow => WhatsappFlowsAPI.publish(flow.inbox_id, flow.id),
  },
  deprecate: {
    prefix: 'DEPRECATE',
    call: flow => WhatsappFlowsAPI.deprecate(flow.inbox_id, flow.id),
  },
  delete: {
    prefix: 'DELETE',
    call: flow => WhatsappFlowsAPI.deleteDraft(flow.inbox_id, flow.id),
  },
};

export function useFlowActions({ onSaved, onDeleted }) {
  const { t } = useI18n();
  const confirmDialog = ref(null);
  const pendingAction = ref(null);
  const pendingFlow = ref(null);
  const isActing = ref(false);

  // Lead rules turned on that use this Flow: deleting the draft turns them off.
  const activeLeadRuleNames = computed(() =>
    (pendingFlow.value?.lead_rules || [])
      .filter(rule => rule.active)
      .map(rule => rule.name)
  );

  const pendingTexts = computed(() => {
    const prefix = ACTIONS[pendingAction.value]?.prefix;
    if (!prefix) return { title: '', body: '', confirm: '' };
    let body = t(`WHATSAPP_FLOWS.ACTIONS.${prefix}_BODY`);
    if (prefix === 'DELETE' && activeLeadRuleNames.value.length) {
      body = `${body} ${t('WHATSAPP_FLOWS.ACTIONS.DELETE_RULES', {
        names: activeLeadRuleNames.value.join(', '),
      })}`;
    }
    return {
      title: t(`WHATSAPP_FLOWS.ACTIONS.${prefix}_TITLE`),
      body,
      confirm: t(`WHATSAPP_FLOWS.ACTIONS.${prefix}_CONFIRM`),
    };
  });

  const successText = (action, data) => {
    const turnedOff = action === 'delete' ? data?.deactivated_lead_rules : [];
    if (turnedOff?.length) {
      return t('WHATSAPP_FLOWS.ACTIONS.DELETE_SUCCESS_RULES', {
        names: turnedOff.join(', '),
      });
    }
    return t(`WHATSAPP_FLOWS.ACTIONS.${ACTIONS[action].prefix}_SUCCESS`);
  };

  const askAction = (action, flow) => {
    pendingAction.value = action;
    pendingFlow.value = flow;
    confirmDialog.value?.open();
  };

  const runAction = async () => {
    const action = pendingAction.value;
    const flow = pendingFlow.value;
    if (!ACTIONS[action] || !flow) return;
    isActing.value = true;
    try {
      const { data } = await ACTIONS[action].call(flow);
      useAlert(successText(action, data));
      confirmDialog.value?.close();
      if (action === 'delete') onDeleted?.(flow);
      else onSaved?.(data);
    } catch (error) {
      // Nothing changed here (the draft stays); a refused token links to the inbox.
      alertFlowError(
        error,
        t('WHATSAPP_FLOWS.ACTIONS.ERROR'),
        t('WHATSAPP_FLOWS.META_TOKEN.ACTION')
      );
    } finally {
      isActing.value = false;
    }
  };

  return { confirmDialog, isActing, pendingTexts, askAction, runAction };
}
